import Darwin
import Foundation

/// This Mac's memory in use, as Activity Monitor's Memory tab counts it: Memory Used is App Memory plus Wired Memory
/// plus Compressed, over the physical memory. The Shell Space's meter shows it, labelled as memory, never as a quota.
public struct SystemMemory: Equatable, Sendable {
    /// The pressure macOS reports (`kern.memorystatus_vm_pressure_level`), which Activity Monitor's Memory Pressure
    /// graph draws in its three states.
    public enum Pressure: Int, Equatable, Sendable {
        case normal = 1
        case warning = 2
        case critical = 4

        /// In words, so the state never rests on colour alone.
        public var name: String {
            switch self {
            case .normal: "Normal"
            case .warning: "Elevated"
            case .critical: "Critical"
            }
        }
    }

    /// The page counts Memory Used is made of, from `host_statistics64(HOST_VM_INFO64)`.
    public struct Pages: Equatable, Sendable {
        /// Anonymous pages (vm_stat's "Anonymous pages"): memory apps allocated.
        public var anonymous: UInt64
        /// Purgeable pages, which the system can take back at once, so Activity Monitor leaves them out of App Memory.
        public var purgeable: UInt64
        /// Wired pages, which can't be compressed or paged out.
        public var wired: UInt64
        /// Pages the compressor occupies (vm_stat's "Pages occupied by compressor").
        public var compressor: UInt64

        public init(anonymous: UInt64, purgeable: UInt64, wired: UInt64, compressor: UInt64) {
            self.anonymous = anonymous
            self.purgeable = purgeable
            self.wired = wired
            self.compressor = compressor
        }

        /// App Memory + Wired Memory + Compressed, in pages.
        public var used: UInt64 { anonymous.subtractingClamped(purgeable) + wired + compressor }
    }

    public let usedBytes: UInt64
    public let physicalBytes: UInt64
    public let pressure: Pressure?
    public let sampledAt: Date

    public init(pages: Pages, pageSize: UInt64, physicalBytes: UInt64, pressure: Pressure?, sampledAt: Date) {
        self.usedBytes = min(physicalBytes, pages.used * pageSize)
        self.physicalBytes = physicalBytes
        self.pressure = pressure
        self.sampledAt = sampledAt
    }

    /// Memory Used over physical memory, 0 to 100.
    public var usedPercent: Double {
        physicalBytes == 0 ? 0 : Double(usedBytes) / Double(physicalBytes) * 100
    }

    /// The value as the meters print it: "82%".
    public var percentText: String { "\(Int(usedPercent.rounded(.toNearestOrEven)))%" }

    public var usedGigabytesText: String { Self.gigabytes(usedBytes, decimals: 1) }
    public var totalGigabytesText: String { Self.gigabytes(physicalBytes, decimals: 0) }

    /// Used and installed memory in Activity Monitor's units (GB of 1,024 MB): "13.2 of 16 GB".
    public var amountText: String {
        "\(usedGigabytesText) of \(totalGigabytesText) GB"
    }

    /// What VoiceOver reads after "Memory": "82 percent used, 13.2 of 16 GB, pressure normal".
    public var spoken: String {
        var parts = ["\(Int(usedPercent.rounded(.toNearestOrEven))) percent used", amountText]
        if let pressure { parts.append("pressure " + pressure.name.lowercased()) }
        return parts.joined(separator: ", ")
    }

    /// The parts a meter shows. Samples that print the same are equal for drawing, so the meters redraw only when
    /// a printed value changes, however often the memory is sampled.
    public var printed: [String] { [percentText, amountText, pressure?.name ?? ""] }

    static func gigabytes(_ bytes: UInt64, decimals: Int) -> String {
        let value = Double(bytes) / 1_073_741_824
        if decimals == 0 || value.rounded() == value { return String(Int(value.rounded())) }
        return String(format: "%.\(decimals)f", value)
    }

    /// This app's own memory in MiB, as Activity Monitor's Memory column counts it. It includes drawing layers, graphics
    /// memory and compressed pages, which the resident size leaves out, so that size can be a small part of the total.
    public static func footprintMegabytes() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : nil
    }

    // Installed RAM and the page size are fixed for this process. Pressure and page counts are live.
    private static let installedBytes = ProcessInfo.processInfo.physicalMemory
    private static let pageBytes: UInt64 = {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var size: vm_size_t = 0
        return host_page_size(host, &size) == KERN_SUCCESS ? UInt64(size) : 0
    }()

    /// Read the current page counts and pressure without starting a process.
    public static func read(now: Date = .now) -> SystemMemory? {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &statistics) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, installedBytes > 0, pageBytes > 0 else { return nil }
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let pressure = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0
            ? Pressure(rawValue: Int(level)) : nil
        let pages = Pages(anonymous: UInt64(statistics.internal_page_count), purgeable: UInt64(statistics.purgeable_count),
                          wired: UInt64(statistics.wire_count), compressor: UInt64(statistics.compressor_page_count))
        return SystemMemory(pages: pages, pageSize: pageBytes, physicalBytes: installedBytes, pressure: pressure,
                            sampledAt: now)
    }
}

private extension UInt64 {
    func subtractingClamped(_ other: UInt64) -> UInt64 { self > other ? self - other : 0 }
}
