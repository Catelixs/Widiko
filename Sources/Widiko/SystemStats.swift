import Combine
import Foundation
import IOKit.ps

/// Processor, memory, storage and battery, all from 0 to 1. Only measures while a widget shows it.
final class SystemStats: ObservableObject {
    static let shared = SystemStats()

    private(set) var values: [StatKind: Double] = [:]
    /// Bytes per second.
    private(set) var rates: [StatKind: Double] = [:]
    /// What the graphs show, from 0 to 1 or in bytes per second.
    private(set) var past: [StatKind: [Double]] = [:]
    static let moments = 60
    private var graphs: Set<StatKind> = []
    /// Covered widgets are not drawn again; only their graphs go on, because they show the last two minutes.
    private var isSeen = true
    private var lastTraffic: TimeInterval?
    private var lastCounters: [String: (UInt32, UInt32)] = [:]

    static let sample: [StatKind: Double] = [.cpu: 0.34, .memory: 0.58, .disk: 0.46, .battery: 0.82]

    /// What a meter shows: a part from 0 to 1 when there is one, and the text.
    func reading(_ kind: StatKind, now: Date = Date(), sample: Bool = false) -> (part: Double?, text: String) {
        if kind.isTextOnly {
            if kind == .uptime { return (nil, Self.uptime(now)) }
            guard let rate = sample ? (kind == .download ? 2_400_000 : 310_000) : rates[kind] else { return (nil, "–") }
            return (nil, Self.speed(rate))
        }
        let part = kind.isClock ? kind.passed(now) : sample ? Self.sample[kind] : values[kind]
        return (part, part.map { "\(Int(($0 * 100).rounded(kind.isClock ? .down : .toNearestOrAwayFromZero)))%" } ?? "–")
    }

    /// From 0 to 1. A speed is compared with the highest one that can be seen, but silence stays flat.
    func graph(_ kind: StatKind, sample: Bool = false) -> [Double] {
        if sample {
            let shift = Double(StatKind.allCases.firstIndex(of: kind) ?? 0)
            return (0..<Self.moments).map { let x = Double($0) / 6 + shift * 2; return 0.42 + 0.2 * sin(x) + 0.14 * sin(x * 2.3 + shift) + 0.08 * sin(x * 5.1) }
        }
        let all = past[kind] ?? []
        guard kind.isTextOnly else { return all }
        let most = max(200_000, all.max() ?? 0)
        return all.map { $0 / most }
    }

    static func speed(_ rate: Double) -> String {
        rate >= 999_500 ? String(format: "%.1f MB/s", locale: .current, rate / 1_000_000) : "\(Int((rate / 1000).rounded())) kB/s"
    }

    private static func uptime(_ now: Date) -> String {
        var start = timeval(), size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &start, &size, nil, 0) == 0, start.tv_sec > 0 else { return "–" }
        let minutes = max(0, Int(now.timeIntervalSince1970) - start.tv_sec) / 60
        return minutes >= 1440 ? L("%lldd %lldh", minutes / 1440, minutes / 60 % 24) : L("%lldh %lldm", minutes / 60, minutes % 60)
    }

    /// What a port moved since the last time. Its counter is small and starts over when it is full, but also when the port is
    /// plugged in again: then it seems to have moved more than a port can, and this moment is skipped.
    static func moved(_ old: UInt32, _ new: UInt32, _ seconds: TimeInterval) -> UInt64 {
        let moved = new &- old
        // The fastest port of a Mac moves 1.25 GB a second.
        return new >= old || Double(moved) <= min(1_250_000_000 * seconds, Double(UInt32.max / 2)) ? UInt64(moved) : 0
    }

    /// Reads the counters of every network port.
    private func traffic() {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return }
        defer { freeifaddrs(list) }
        var counters: [String: (UInt32, UInt32)] = [:], port = list
        while let current = port?.pointee {
            defer { port = current.ifa_next }
            let name = String(cString: current.ifa_name)
            // Wi-Fi and cables; a VPN would count everything twice.
            guard name.hasPrefix("en"), current.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = current.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            counters[name] = (data.ifi_ibytes, data.ifi_obytes)
        }
        count(counters, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Adds what all ports moved. A port that is gone is forgotten.
    func count(_ counters: [String: (UInt32, UInt32)], at now: TimeInterval) {
        var down: UInt64 = 0, up: UInt64 = 0
        let seconds = now - (lastTraffic ?? now)
        for (name, new) in counters {
            guard let last = lastCounters[name] else { continue }
            down += Self.moved(last.0, new.0, seconds)
            up += Self.moved(last.1, new.1, seconds)
        }
        lastCounters = counters
        if let last = lastTraffic, now > last {
            let new: [StatKind: Double] = [.download: Self.shown(Double(down) / (now - last)), .upload: Self.shown(Double(up) / (now - last))]
            rates = new
        }
        lastTraffic = now
    }

    /// As precise as the text: a smaller change would draw every meter again for nothing.
    static func shown(_ rate: Double) -> Double { let step = rate >= 999_500 ? 100_000.0 : 1000; return (rate / step).rounded() * step }

    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var round = 0
    /// What is on the desktop; nothing else is measured.
    private var wanted = Set(StatKind.allCases)

    /// Which meters can be seen now, and which graphs there are, also covered ones; none means that nothing is measured.
    func setActive(_ seen: Set<StatKind>, graphs: Set<StatKind> = []) {
        let kinds = seen.union(graphs), isBack = !isSeen && !seen.isEmpty
        isSeen = !seen.isEmpty
        self.graphs = graphs
        if past.keys.contains(where: { !graphs.contains($0) }) { past = past.filter { graphs.contains($0.key) } }
        if isBack { objectWillChange.send() }
        if kinds.isEmpty {
            timer?.invalidate()
            timer = nil
            // Otherwise the first speed is the average of the whole pause.
            lastTraffic = nil
            lastCounters = [:]
        } else if timer == nil || kinds != wanted {
            wanted = kinds
            round = 0
            measure(adds: false)
            // The processor needs two moments to compare: do not wait long for the first number.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in if let self, self.timer != nil { self.measure(adds: self.past.isEmpty) } }
            startTimer()
        }
    }

    private func startTimer() {
        timer?.invalidate()
        // Less often when the Mac has to be careful with its battery.
        let seconds = ProcessInfo.processInfo.isLowPowerModeEnabled ? 6.0 : 2
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in self?.measure() }
        timer.tolerance = seconds / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private init() {
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in if self?.timer != nil { self?.startTimer() } }
        // The moment macOS knows another percentage, as in the menu bar.
        if let source = IOPSNotificationCreateRunLoopSource({ _ in SystemStats.shared.readBattery() }, nil)?.takeRetainedValue() { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private func readBattery() {
        guard timer != nil, wanted.contains(.battery), let new = Self.battery().map({ ($0 * 100).rounded() / 100 }), new != values[.battery] else { return }
        if isSeen { objectWillChange.send() }
        values[.battery] = new
    }

    /// `adds`: this moment is a point in the graphs, which are as far apart as the measurements.
    func measure(adds: Bool = true) {
        var new = values
        let old = (values, rates)
        // Whole percentages, as they are shown.
        func tidy(_ part: Double?) -> Double? { part.map { ($0 * 100).rounded() / 100 } }
        if wanted.contains(.cpu) { new[.cpu] = tidy(cpu()) ?? new[.cpu] }
        if wanted.contains(.memory) { new[.memory] = tidy(memory()) }
        if wanted.contains(.download) || wanted.contains(.upload) { traffic() }
        // This barely changes.
        if round % 15 == 0, wanted.contains(.disk) { new[.disk] = tidy(disk()) }
        if wanted.contains(.battery) { new[.battery] = tidy(Self.battery()) }
        round += 1
        let isNew = adds && !graphs.isEmpty
        if isSeen, isNew || new != old.0 || rates != old.1 { objectWillChange.send() }
        values = new
        guard isNew else { return }
        for kind in graphs { if let now = kind.isTextOnly ? rates[kind] : new[kind] { past[kind] = Array(((past[kind] ?? []) + [now]).suffix(Self.moments)) } }
    }

    private func cpu() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3), total = busy + UInt64(t.2)
        defer { lastTicks = (busy, total) }
        // The counters start over after a long time: skip that one measurement.
        guard let last = lastTicks, total > last.total, busy >= last.busy else { return nil }
        return min(1, Double(busy - last.busy) / Double(total - last.total))
    }

    private func memory() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        // Like "Memory Used" in Activity Monitor: apps, wired and compressed.
        let apps = UInt64(info.internal_page_count) - min(UInt64(info.purgeable_count), UInt64(info.internal_page_count))
        let pages = apps + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        return min(1, Double(pages * UInt64(getpagesize())) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    private func disk() -> Double? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0,
              let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return min(1, max(0, 1 - Double(free) / Double(total)))
    }

    /// Nil on a Mac without a battery.
    static func battery() -> Double? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return Double(now) / Double(full)
        }
        return nil
    }
}
