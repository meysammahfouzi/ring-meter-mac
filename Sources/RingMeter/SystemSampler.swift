import Foundation
import Darwin

/// Reads CPU load, memory and swap once per second.
/// cpu and ram are fractions from 0 to 1.
@MainActor
final class SystemSampler: ObservableObject {
    @Published private(set) var cpu: Double = 0
    @Published private(set) var ram: Double = 0
    @Published private(set) var swapGB: Double = 0

    // Extra detail for the menu bar dropdown (not observed by the views).
    private(set) var cpuUser: Double = 0
    private(set) var cpuSystem: Double = 0
    private(set) var ramUsedGB: Double = 0
    private(set) var ramTotalGB: Double = 0
    private(set) var cpuHistory: [Double] = []

    private var timer: Timer?
    private var lastTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?

    func start() {
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    private func sample() {
        if let value = readCPU() {
            cpu = value
            cpuHistory.append(value)
            if cpuHistory.count > 24 { cpuHistory.removeFirst() }
        }
        if let value = readRAM() { ram = value }
        if let value = readSwapGB() { swapGB = value }
    }

    // MARK: CPU

    /// Busy share of all cores since the previous call (user + system + nice).
    private func readCPU() -> Double? {
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var info = host_cpu_load_info()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let now = (
            user: info.cpu_ticks.0,
            system: info.cpu_ticks.1,
            idle: info.cpu_ticks.2,
            nice: info.cpu_ticks.3
        )
        defer { lastTicks = now }
        guard let last = lastTicks else { return nil }

        let user = Double(now.user &- last.user) + Double(now.nice &- last.nice)
        let system = Double(now.system &- last.system)
        let idle = Double(now.idle &- last.idle)
        let total = user + system + idle
        guard total > 0 else { return nil }

        cpuUser = user / total
        cpuSystem = system / total
        return min(1, max(0, (user + system) / total))
    }

    // MARK: Memory

    /// Matches Activity Monitor's "Memory Used": app memory + wired + compressed.
    private func readRAM() -> Double? {
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var stats = vm_statistics64()
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)

        let appPages = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        let usedPages = appPages + Double(stats.wire_count) + Double(stats.compressor_page_count)
        let usedBytes = usedPages * Double(pageSize)
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard total > 0 else { return nil }

        ramUsedGB = usedBytes / 1_073_741_824
        ramTotalGB = total / 1_073_741_824
        return min(1, max(0, usedBytes / total))
    }

    // MARK: Swap

    private func readSwapGB() -> Double? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return Double(usage.xsu_used) / 1_073_741_824
    }
}
