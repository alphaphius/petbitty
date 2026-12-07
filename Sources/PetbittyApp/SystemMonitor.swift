import Foundation
import IOKit
import IOKit.ps
import Darwin

struct SystemSnapshot {
    var battery: Int?
    var charging = false
    var cpu: Int?
    var memory: Int?
    var diskGB: Int?
    var memoryUsedGiB: Double?
    var memoryTotalGiB: Double?
    var swapUsedGiB: Double?
    var network: NetworkRates?
    var awakeSeconds: Double?
    var thermalPressure: String?
    var powerSource: String?
    var lowPowerMode = false
    var loadAverage: [Double]?
    var batteryMinutesRemaining: Int?
    var batteryTemperatureCelsius: Double?

    var batteryEstimate: String? {
        guard let minutes = batteryMinutesRemaining, minutes > 0 else { return nil }
        let time = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        return charging ? "\(time) until full" : "\(time) remaining"
    }

    func detail(for metric: ExtraMetric) -> String? {
        switch metric {
        case .batteryTemperature: return batteryTemperatureCelsius.map { "Battery \(Self.decimal($0)) °C" }
        case .swap: return swapUsedGiB.map { "Swap \(Self.decimal($0)) GiB used" }
        case .network: return network.map { "Network ↓ \(Self.rate($0.received)) · ↑ \(Self.rate($0.sent))" }
        case .uptime: return awakeSeconds.map { "Awake time \(Int($0) / 3600)h \(Int($0) % 3600 / 60)m" }
        case .thermal: return thermalPressure.map { "Thermal pressure · \($0)" }
        case .power: return powerSource.map { "\($0) · Low Power Mode \(lowPowerMode ? "on" : "off")" }
        case .loadAverage:
            guard let loadAverage, loadAverage.count == 3 else { return nil }
            return "CPU load \(loadAverage.map { Self.decimal($0) }.joined(separator: " / ")) · 1/5/15 min"
        }
    }

    private static func decimal(_ value: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) }
    private static func rate(_ bytes: Double) -> String {
        bytes >= 1_000_000 ? "\(decimal(bytes / 1_000_000)) MB/s" : "\(decimal(bytes / 1000)) KB/s"
    }

    func messages(preferences: Preferences) -> [String] {
        var lines: [String] = []
        if preferences.battery, let battery { lines.append("Battery \(battery)%\(charging ? " · Charging" : "")") }
        if preferences.cpu, let cpu { lines.append("CPU \(cpu)% · \(cpu > 80 ? "Working hard" : "All good")") }
        if preferences.memory, let memory {
            if let memoryUsedGiB, let memoryTotalGiB { lines.append("Memory \(memory)% · \(Self.decimal(memoryUsedGiB))/\(Self.decimal(memoryTotalGiB)) GiB") }
            else { lines.append("Memory \(memory)%") }
        }
        if preferences.disk, let diskGB { lines.append("\(diskGB) GB free on your Mac") }
        for metric in ExtraMetric.allCases where preferences.isEnabled(metric) {
            if let detail = detail(for: metric) { lines.append(detail) }
        }
        return lines
    }
}

struct NetworkCounters {
    var received: UInt64
    var sent: UInt64
}

struct NetworkRates {
    var received: Double
    var sent: Double
}

final class NetworkRateSampler {
    private var previous: (time: Double, interfaces: [String: NetworkCounters])?

    func sample(_ interfaces: [String: NetworkCounters], time: Double) -> NetworkRates? {
        defer { previous = (time, interfaces) }
        guard let previous, time.isFinite, time > previous.time, !interfaces.isEmpty else { return nil }
        var received = 0.0, sent = 0.0, matched = false
        for (name, current) in interfaces {
            guard let old = previous.interfaces[name], current.received >= old.received, current.sent >= old.sent else { continue }
            received += Double(current.received - old.received)
            sent += Double(current.sent - old.sent)
            matched = true
        }
        guard matched else { return nil }
        return NetworkRates(received: received / (time - previous.time), sent: sent / (time - previous.time))
    }
}

enum SystemReadingMath {
    static func batteryCelsius(raw: Double) -> Double? {
        let celsius = raw / 100
        return (-25...85).contains(celsius) && raw != 0 ? celsius : nil
    }

    static func memoryUsed(total: Double, pageSize: Double, free: UInt32, inactive: UInt32) -> Double {
        // The kernel already includes speculative pages in the free counter.
        let reclaimable = (Double(free) + Double(inactive)) * pageSize
        return min(total, max(0, total - reclaimable))
    }
}

struct MeasurementHistory {
    private(set) var battery: [Int?] = []
    private(set) var cpu: [Int?] = []
    private(set) var memory: [Int?] = []

    mutating func append(_ snapshot: SystemSnapshot) {
        Self.append(snapshot.battery, to: &battery)
        Self.append(snapshot.cpu, to: &cpu)
        Self.append(snapshot.memory, to: &memory)
    }

    private static func append(_ value: Int?, to samples: inout [Int?]) {
        samples.append(value)
        if samples.count > 60 { samples.removeFirst() }
    }
}

final class SystemMonitor {
    private var lastTicks: (Double, Double)?
    private let networkSampler = NetworkRateSampler()

    static func batteryTemperature() -> Double? {
        // The smart battery exposes its physical temperature in hundredths of °C.
        // The separate VirtualTemperature property is not a battery sensor.
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let raw = IORegistryEntryCreateCFProperty(service, "Temperature" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber
        return raw.flatMap { SystemReadingMath.batteryCelsius(raw: $0.doubleValue) }
    }

    func read(includeBatteryTemperature: Bool = false) -> SystemSnapshot {
        var snapshot = SystemSnapshot()
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            if let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? {
                switch source {
                case kIOPSACPowerValue: snapshot.powerSource = "Power adapter"
                case kIOPSBatteryPowerValue: snapshot.powerSource = "Battery power"
                case kIOPMUPSPowerKey: snapshot.powerSource = "UPS power"
                default: break
                }
            }
            for source in sources {
                guard let data = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      data[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let current = data[kIOPSCurrentCapacityKey] as? Int,
                      let maximum = data[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
                snapshot.battery = min(100, max(0, current * 100 / maximum))
                snapshot.charging = data[kIOPSIsChargingKey] as? Bool ?? false
                let timeKey = snapshot.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
                if let minutes = data[timeKey] as? Int, minutes > 0 {
                    snapshot.batteryMinutesRemaining = minutes
                }
                break
            }
        }
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let values = load.cpu_ticks
            let busy = Double(values.0) + Double(values.1) + Double(values.3)
            let total = busy + Double(values.2)
            if let previous = lastTicks, total > previous.1, busy >= previous.0 {
                snapshot.cpu = min(100, max(0, Int((busy - previous.0) / (total - previous.1) * 100)))
            }
            lastTicks = (busy, total)
        }
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let vmResult = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vmResult == KERN_SUCCESS {
            var pageSize: vm_size_t = 0
            let total = Double(ProcessInfo.processInfo.physicalMemory)
            if host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS, pageSize > 0, total > 0 {
                let used = SystemReadingMath.memoryUsed(total: total, pageSize: Double(pageSize),
                                                       free: vm.free_count, inactive: vm.inactive_count)
                snapshot.memory = Int((used / total * 100).rounded())
                snapshot.memoryUsedGiB = used / 1_073_741_824
                snapshot.memoryTotalGiB = total / 1_073_741_824
            }
        }
        if let values = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let free = values.volumeAvailableCapacityForImportantUsage {
            snapshot.diskGB = Int(free / 1_000_000_000)
        }
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            snapshot.swapUsedGiB = Double(swap.xsu_used) / 1_073_741_824
        }
        let process = ProcessInfo.processInfo
        snapshot.awakeSeconds = process.systemUptime
        snapshot.lowPowerMode = process.isLowPowerModeEnabled
        switch process.thermalState {
        case .nominal: snapshot.thermalPressure = "Nominal"
        case .fair: snapshot.thermalPressure = "Fair"
        case .serious: snapshot.thermalPressure = "Serious"
        case .critical: snapshot.thermalPressure = "Critical"
        @unknown default: break
        }
        var averages = [Double](repeating: 0, count: 3)
        if getloadavg(&averages, 3) == 3 { snapshot.loadAverage = averages }
        snapshot.network = networkSampler.sample(Self.networkCounters(), time: process.systemUptime)
        if includeBatteryTemperature { snapshot.batteryTemperatureCelsius = Self.batteryTemperature() }
        return snapshot
    }

    private static func networkCounters() -> [String: NetworkCounters] {
        // NET_RT_IFLIST2 exposes 64-bit counters; getifaddrs uses 32-bit byte
        // totals on macOS and can wrap during a fast transfer.
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0,
              length > 0, length <= 16 * 1024 * 1024 else { return [:] }
        var data = Data(count: length)
        let result = data.withUnsafeMutableBytes { bytes in sysctl(&mib, u_int(mib.count), bytes.baseAddress, &length, nil, 0) }
        guard result == 0 else { return [:] }
        return data.withUnsafeBytes { bytes in
            var offset = 0, counters: [String: NetworkCounters] = [:]
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageSize = Int(header.ifm_msglen)
                guard messageSize > 0, offset + messageSize <= length else { break }
                defer { offset += messageSize }
                guard header.ifm_type == RTM_IFINFO2, messageSize >= MemoryLayout<if_msghdr2>.size else { continue }
                let info = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard info.ifm_flags & IFF_UP != 0, info.ifm_flags & IFF_LOOPBACK == 0 else { continue }
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(info.ifm_index), &name) != nil else { continue }
                let interface = String(cString: name)
                // Physical Ethernet/Wi-Fi totals avoid counting VPN, AWDL,
                // loopback and bridge traffic a second time.
                guard interface.hasPrefix("en") else { continue }
                counters[interface] = NetworkCounters(received: info.ifm_data.ifi_ibytes, sent: info.ifm_data.ifi_obytes)
            }
            return counters
        }
    }
}
