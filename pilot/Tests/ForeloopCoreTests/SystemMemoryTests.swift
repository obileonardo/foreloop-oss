import Darwin
import Foundation
import Testing
@testable import ForeloopCore

// The Shell Space's meter is this Mac's memory, counted as Activity Monitor counts Memory Used.

@Test func memoryUsedIsAppMemoryPlusWiredPlusCompressed() {
    // vm_stat on a 16 GB Mac, 6 Dec 2026: 16 KB pages, 305,238 anonymous, 10,286 purgeable, 285,505 wired and
    // 281,513 occupied by the compressor. Memory Used is 861,970 pages: 13.2 of 16 GB, 82 percent.
    let pages = SystemMemory.Pages(anonymous: 305_238, purgeable: 10_286, wired: 285_505, compressor: 281_513)
    #expect(pages.used == 861_970)
    let sample = SystemMemory(pages: pages, pageSize: 16_384, physicalBytes: 17_179_869_184, pressure: .normal,
                              sampledAt: .now)
    #expect(sample.usedBytes == 861_970 * 16_384)
    #expect(abs(sample.usedPercent - 82.2) < 0.05)
    #expect(sample.percentText == "82%")
    #expect(sample.amountText == "13.2 of 16 GB")
    #expect(sample.spoken == "82 percent used, 13.2 of 16 GB, pressure normal")
}

@Test func memoryReadingStaysOnItsScale() {
    // More purgeable than anonymous never goes negative; more pages than memory never passes 100 percent.
    let empty = SystemMemory(pages: .init(anonymous: 10, purgeable: 50, wired: 0, compressor: 0), pageSize: 16_384,
                             physicalBytes: 17_179_869_184, pressure: nil, sampledAt: .now)
    #expect(empty.usedBytes == 0 && empty.percentText == "0%")
    #expect(empty.spoken == "0 percent used, 0 of 16 GB")
    let full = SystemMemory(pages: .init(anonymous: 2_000_000, purgeable: 0, wired: 0, compressor: 0), pageSize: 16_384,
                            physicalBytes: 17_179_869_184, pressure: .critical, sampledAt: .now)
    #expect(full.usedPercent == 100 && full.percentText == "100%")
    #expect(SystemMemory(pages: .init(anonymous: 1, purgeable: 0, wired: 0, compressor: 0), pageSize: 4_096,
                         physicalBytes: 0, pressure: nil, sampledAt: .now).usedPercent == 0)
}

@Test func memoryPressureReadsInWords() {
    #expect(SystemMemory.Pressure(rawValue: 1) == .normal)
    #expect(SystemMemory.Pressure(rawValue: 2) == .warning)
    #expect(SystemMemory.Pressure(rawValue: 4) == .critical)
    #expect(SystemMemory.Pressure(rawValue: 3) == nil)
    #expect([SystemMemory.Pressure.normal, .warning, .critical].map(\.name) == ["Normal", "Elevated", "Critical"])
    // Critical pressure is the only state Roadster's memory tape draws in the alert colour.
    let pages = SystemMemory.Pages(anonymous: 900_000, purgeable: 0, wired: 0, compressor: 0)
    let critical = SystemMemory(pages: pages, pageSize: 16_384, physicalBytes: 17_179_869_184, pressure: .critical,
                                sampledAt: .now)
    let reading = PilotQuota.memory(critical)
    #expect(reading.warns && reading.threshold == nil && reading.footLabel == "Pressure" && reading.footValue == "Critical")
    let warning = SystemMemory(pages: pages, pageSize: 16_384, physicalBytes: 17_179_869_184, pressure: .warning,
                               sampledAt: .now)
    #expect(!PilotQuota.memory(warning).warns && PilotQuota.memory(warning).footValue == "Elevated")
}

@Test func memoryRedrawsOnlyWhenAPrintedValueChanges() {
    let pages = SystemMemory.Pages(anonymous: 500_000, purgeable: 0, wired: 100_000, compressor: 0)
    let first = SystemMemory(pages: pages, pageSize: 16_384, physicalBytes: 17_179_869_184, pressure: .normal,
                             sampledAt: .now)
    var nudged = pages
    nudged.anonymous += 10
    let second = SystemMemory(pages: nudged, pageSize: 16_384, physicalBytes: 17_179_869_184, pressure: .normal,
                              sampledAt: .now.addingTimeInterval(2))
    #expect(first != second && first.printed == second.printed)
}

@Test func memoryReadsThisMac() throws {
    let sample = try #require(SystemMemory.read())
    var physical: UInt64 = 0
    var size = MemoryLayout<UInt64>.size
    #expect(sysctlbyname("hw.memsize", &physical, &size, nil, 0) == 0)
    #expect(sample.physicalBytes == physical)
    #expect(sample.usedBytes > 0 && sample.usedBytes <= physical)
    #expect(sample.pressure != nil)
}

/// The kernel's own count for this process, which Activity Monitor shows. Memory is touched first, so a figure that
/// leaves out part of it, or that counts shared and discardable pages, is far off.
@Test func theAppsOwnFigureIsTheOneActivityMonitorShows() throws {
    func kernel() throws -> Double {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        try #require(result == 0)
        return Double(usage.ri_phys_footprint) / 1_048_576
    }
    let block = UnsafeMutableRawPointer.allocate(byteCount: 64 << 20, alignment: 16_384)
    defer { block.deallocate() }
    memset(block, 1, 64 << 20)
    // Other tests run at the same time, so the kernel is asked on both sides of the app's own reading.
    let before = try kernel()
    let own = try #require(SystemMemory.footprintMegabytes())
    let after = try kernel()
    #expect(own >= min(before, after) - 1 && own <= max(before, after) + 1, "The app read \(own) between \(before) and \(after)")
}

@Test func repeatedMemoryReadsKeepLiveTimestampsAndInstalledCapacity() throws {
    for index in 0..<10 {
        let instant = Date(timeIntervalSince1970: Double(index))
        let sample = try #require(SystemMemory.read(now: instant))
        #expect(sample.sampledAt == instant)
        #expect(sample.physicalBytes == ProcessInfo.processInfo.physicalMemory)
        #expect(sample.usedBytes > 0 && sample.usedBytes <= sample.physicalBytes)
    }
}
