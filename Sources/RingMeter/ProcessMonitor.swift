import Foundation

/// One app (or process group) and what it is using right now.
struct ProcessUsage: Identifiable, Equatable {
    let name: String
    /// Percent of one CPU core, like Activity Monitor (100 = one full core, so it can exceed 100).
    let cpu: Double
    /// Resident memory in megabytes.
    let memoryMB: Double

    var id: String { name }
}

/// Finds the apps using the most CPU and memory.
/// It only works while the drop-down panel is open, so it costs nothing the rest of the time.
@MainActor
final class ProcessMonitor: ObservableObject {
    /// Whether the drop-down panel is open. Changing it starts or stops the sampling.
    @Published var isOpen = false {
        didSet { isOpen ? start() : stop() }
    }
    @Published private(set) var topCPU: [ProcessUsage] = []
    @Published private(set) var topMemory: [ProcessUsage] = []

    private let rowCount = 3
    private var timer: Timer?
    private var busy = false

    func toggle() { isOpen.toggle() }

    private func start() {
        timer?.invalidate()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard !busy else { return }
        busy = true
        Task {
            let all = await Task.detached(priority: .utility) {
                ProcessMonitor.readProcesses()
            }.value
            self.busy = false
            guard self.isOpen else { return }
            self.topCPU = Array(all.sorted { $0.cpu > $1.cpu }.prefix(self.rowCount))
            self.topMemory = Array(all.sorted { $0.memoryMB > $1.memoryMB }.prefix(self.rowCount))
        }
    }

    /// Shortens system service names: "com.apple.Virtualization.VirtualMachine" becomes "Virtualization".
    nonisolated private static func friendlyName(_ name: String) -> String {
        guard name.hasPrefix("com.") else { return name }
        let parts = name.split(separator: ".").map(String.init)
        // Skip the "com.vendor." start and keep the first meaningful word.
        return parts.count > 2 ? parts[2] : name
    }

    /// Runs `ps` once and adds up all processes that belong to the same app
    /// (for example every "Google Chrome Helper" counts toward "Google Chrome").
    nonisolated private static func readProcesses() -> [ProcessUsage] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-A", "-c", "-o", "pcpu=,rss=,comm="]
        task.environment = ["LC_ALL": "C"]   // always print numbers with a dot, whatever the system language
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }

        var totals: [String: (cpu: Double, kb: Double)] = [:]
        for line in text.split(separator: "\n") {
            // "  12.3  456789 Google Chrome Helper": two numbers, then a name that may contain spaces.
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3,
                  let cpu = Double(parts[0].replacingOccurrences(of: ",", with: ".")),
                  let kb = Double(parts[1]) else { continue }
            var name = String(parts[2])
            if name == "ps" { continue }
            if let range = name.range(of: " Helper") {
                name = String(name[..<range.lowerBound])
            }
            name = friendlyName(name)
            let previous = totals[name] ?? (cpu: 0, kb: 0)
            totals[name] = (cpu: previous.cpu + cpu, kb: previous.kb + kb)
        }
        return totals.map {
            ProcessUsage(name: $0.key, cpu: $0.value.cpu, memoryMB: $0.value.kb / 1024)
        }
    }
}
