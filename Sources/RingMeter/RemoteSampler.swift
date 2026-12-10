import Foundation

/// CPU counters from the first line of `/proc/stat`, in jiffies.
struct CPUTimes: Equatable {
    let busy: Double
    let total: Double
}

/// Pure parsing and maths for the remote readings, kept apart from the ssh plumbing.
enum RemoteMath {
    /// `cpu  user nice system idle iowait irq softirq steal ...`
    static func parseCPU(_ line: String) -> CPUTimes? {
        let parts = line.split(whereSeparator: \.isWhitespace)
        guard parts.first == "cpu", parts.count >= 5 else { return nil }
        let values = parts.dropFirst().compactMap { Double($0) }
        guard values.count == parts.count - 1, values.count >= 4 else { return nil }
        let idle = values[3] + (values.count > 4 ? values[4] : 0)   // idle + iowait
        let total = values.prefix(8).reduce(0, +)                   // guest time is already inside user
        return CPUTimes(busy: total - idle, total: total)
    }

    /// Share of the CPU that was busy between two readings, 0...1.
    static func cpuFraction(from previous: CPUTimes, to current: CPUTimes) -> Double? {
        let total = current.total - previous.total
        guard total > 0 else { return nil }
        return min(1, max(0, (current.busy - previous.busy) / total))
    }

    /// Share of memory in use (`1 - MemAvailable / MemTotal`), 0...1.
    static func parseMemory(_ text: String) -> Double? {
        var total: Double?, available: Double?
        for line in text.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2, let value = Double(parts[1]) else { continue }
            if parts[0] == "MemTotal:" { total = value }
            if parts[0] == "MemAvailable:" { available = value }
        }
        guard let total, let available, total > 0 else { return nil }
        return min(1, max(0, 1 - available / total))
    }

    /// Seconds to wait before the next reading: 3, doubling with each further failure in a row,
    /// up to a minute, so an unreachable machine's sshd log is not flooded.
    static func retryDelay(failures: Int) -> TimeInterval {
        let doublings = min(max(failures, 1), 6) - 1
        return min(60, 3 * Double(1 << doublings))
    }

    /// Maps a failed ssh run to what the widget shows.
    static func failureState(exitCode: Int32, stderr: String, timedOut: Bool) -> RemoteSampler.State {
        if timedOut { return .timedOut }
        let text = stderr.lowercased()
        if text.contains("permission denied") || text.contains("authentication failed") { return .authFailed }
        if text.contains("timed out") { return .timedOut }
        return .unreachable
    }
}

/// Reads CPU and RAM of one remote Linux machine by running a short fixed command over the
/// system `ssh`. Authentication, keys and the host's address all come from the user's own
/// `~/.ssh/config` and agent; nothing is stored or logged by the app.
@MainActor
final class RemoteSampler: ObservableObject {
    enum State: Equatable {
        case noHost, connecting, live, unreachable, authFailed, timedOut
    }

    /// The only command that runs on the remote machine. Fixed text, no user input.
    nonisolated static let remoteCommand = "head -n 1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo"

    @Published private(set) var state: State = .noHost
    @Published private(set) var cpu: Double = 0
    @Published private(set) var ram: Double = 0

    private var host: String?
    private var running = false
    private var task: Task<Void, Never>?
    private var previous: CPUTimes?

    /// Sets which host to read and whether to read it at all (only while the Remote page shows).
    func configure(host: String?, active: Bool) {
        let valid = host.flatMap { Self.isSafeAlias($0) ? $0 : nil }
        let hostChanged = valid != self.host
        if hostChanged, let old = self.host { Self.closeMaster(old) }
        self.host = valid
        previous = hostChanged ? nil : previous
        let shouldRun = active && valid != nil
        if !shouldRun {
            task?.cancel(); task = nil; running = false
            if valid == nil { state = .noHost }
            return
        }
        if hostChanged { state = .connecting }
        if running && !hostChanged { return }
        task?.cancel()
        running = true
        task = Task { [weak self] in await self?.loop() }
    }

    /// Closes the shared connection. Called when the app quits.
    func shutdown() {
        task?.cancel()
        if let host { Self.closeMaster(host) }
    }

    /// An alias is passed to ssh as an argument, so only plain host names are accepted.
    nonisolated static func isSafeAlias(_ alias: String) -> Bool {
        guard let first = alias.first, first != "-" else { return false }
        return alias.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil
    }

    private func loop() async {
        var failures = 0   // in a row; a new host starts a new loop, so it starts from zero
        while !Task.isCancelled {
            guard let host else { return }
            let outcome = await Self.sample(host: host)
            if Task.isCancelled || host != self.host { return }
            apply(outcome)
            if case .failed = outcome { failures += 1 } else { failures = 0 }
            let delay = RemoteMath.retryDelay(failures: failures)
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }

    private func apply(_ outcome: Outcome) {
        switch outcome {
        case .failed(let failure):
            previous = nil
            state = failure
        case .output(let text):
            let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
            guard let first = lines.first, let times = RemoteMath.parseCPU(String(first)),
                  let ramValue = RemoteMath.parseMemory(lines.count > 1 ? String(lines[1]) : "") else {
                previous = nil
                state = .unreachable   // not a Linux machine, or an unexpected answer
                return
            }
            defer { previous = times }
            guard let before = previous, let fraction = RemoteMath.cpuFraction(from: before, to: times) else {
                state = .connecting    // the first reading only sets the baseline
                return
            }
            cpu = fraction
            ram = ramValue
            state = .live
        }
    }

    // MARK: ssh

    private enum Outcome {
        case output(String)
        case failed(State)
    }

    /// Folder for the shared-connection sockets (short path: socket names have a length limit).
    nonisolated private static let socketDir: String = {
        let dir = "/tmp/deskwidgets-\(getuid())"
        try? FileManager.default.createDirectory(
            atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        return dir
    }()

    nonisolated private static func baseArguments() -> [String] {
        [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=1",
            "-o", "ControlMaster=auto",
            "-o", "ControlPersist=60",
            "-o", "ControlPath=\(socketDir)/cm-%C",
        ]
    }

    nonisolated private static func sample(host: String) async -> Outcome {
        let result = await run(baseArguments() + ["--", host, remoteCommand], timeout: 8)
        if result.status == 0, !result.timedOut { return .output(result.stdout) }
        return .failed(RemoteMath.failureState(exitCode: result.status, stderr: result.stderr, timedOut: result.timedOut))
    }

    nonisolated private static func closeMaster(_ host: String) {
        guard isSafeAlias(host) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = baseArguments() + ["-O", "exit", "--", host]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    private struct RunResult {
        var status: Int32 = -1
        var stdout = ""
        var stderr = ""
        var timedOut = false
    }

    nonisolated private static func run(_ arguments: [String], timeout: TimeInterval) async -> RunResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
                process.arguments = arguments
                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err
                process.standardInput = FileHandle.nullDevice

                var result = RunResult()
                do { try process.run() } catch {
                    continuation.resume(returning: result)
                    return
                }
                let killer = DispatchWorkItem {
                    result.timedOut = true
                    process.terminate()
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                let errData = err.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                killer.cancel()
                result.status = process.terminationStatus
                result.stdout = String(decoding: outData, as: UTF8.self)
                result.stderr = String(decoding: errData, as: UTF8.self)
                continuation.resume(returning: result)
            }
        }
    }
}
