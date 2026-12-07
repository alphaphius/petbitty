import Foundation
import PetbittyCore

enum BottomReference: String, Codable, CaseIterable {
    case screen, dock
}

struct CharacterPosition: Codable, Equatable {
    var reference: BottomReference = .screen
    var offset = 0.0
}

enum ExtraMetric: String, CaseIterable {
    case swap, network, uptime, thermal, power, loadAverage, batteryTemperature

    var title: String {
        switch self {
        case .swap: return "Swap usage"
        case .network: return "Network download & upload"
        case .uptime: return "Awake time"
        case .thermal: return "Thermal pressure"
        case .power: return "Power source & Low Power Mode"
        case .loadAverage: return "CPU load average"
        case .batteryTemperature: return "Battery temperature"
        }
    }
    var icon: String {
        switch self {
        case .swap: return "externaldrive"
        case .network: return "arrow.up.arrow.down"
        case .uptime: return "clock"
        case .thermal: return "thermometer.medium"
        case .power: return "bolt"
        case .loadAverage: return "waveform.path.ecg"
        case .batteryTemperature: return "thermometer.medium"
        }
    }
}

struct Preferences: Codable, Equatable {
    var character = "somjeed"
    var mode: PetMode = .walk
    var size = 140.0
    var opacity = 1.0
    var speed = 45.0
    var edgeOffset = 8.0
    // Optional so settings written before 0.2.1 still decode in full.
    var positions: [String: CharacterPosition]?
    var dashboardChord: DashboardChord?
    var dashboardHoldSeconds: Double?
    var dashboardAccentRGB: UInt32?

    var dashboardHoldDuration: Double { DashboardHold.normalizedDuration(dashboardHoldSeconds ?? 2) }
    var dashboardAccent: UInt32 { min(dashboardAccentRGB ?? 0xF48135, 0xFFFFFF) }
    var displayOptions: DisplayOptions?
    var clickThrough = true
    var displayID = "primary"
    var reduceMotion = false
    var systemBalloons = true
    var battery = true
    var cpu = true
    var memory = false
    var disk = false
    var extraMetrics: [String]?
    var balloonMinutes = 4.0
    var balloonSeconds = 6.0
    var photosEnabled = true
    var photoMinutes = 60.0
    var photoSeconds = 10.0
    var photoMessage = "Thinking of you"
    var quietEnabled = false
    var quietStart = 22
    var quietEnd = 8
    var hideUntil: Date?
    var photos: [String] = []
    static let defaultGitHubRepository = "alphaphius/petbitty"
    var githubRepository = Self.defaultGitHubRepository
    var checkUpdatesOnLaunch = false

    func isEnabled(_ metric: ExtraMetric) -> Bool { extraMetrics?.contains(metric.rawValue) ?? false }

    mutating func setEnabled(_ metric: ExtraMetric, _ enabled: Bool) {
        var selected = Set(extraMetrics ?? [])
        if enabled { selected.insert(metric.rawValue) } else { selected.remove(metric.rawValue) }
        extraMetrics = selected.sorted()
    }

    var characterPosition: CharacterPosition {
        get { positions?[character] ?? CharacterPosition(reference: .dock, offset: edgeOffset) }
        set {
            var saved = positions ?? [:]
            var position = newValue
            position.offset = Self.bound(position.offset, -16384...16384, fallback: 0)
            saved[character] = position
            positions = saved
        }
    }

    // Keep the existing persisted minute key so older settings remain compatible.
    var systemBalloonIntervalSeconds: Double {
        get { balloonMinutes * 60 }
        set { balloonMinutes = Self.bound(newValue, 1...86400, fallback: 240) / 60 }
    }

    mutating func normalize() {
        displayOptions?.normalize()
        size = Self.bound(size, 70...260, fallback: 140)
        opacity = Self.bound(opacity, 0.15...1, fallback: 1)
        speed = Self.bound(speed, 10...120, fallback: 45)
        edgeOffset = Self.bound(edgeOffset, 0...100, fallback: 8)
        positions = positions?.mapValues { value in
            var position = value
            position.offset = Self.bound(value.offset, -16384...16384, fallback: 0)
            return position
        }
        balloonMinutes = Self.bound(balloonMinutes, (1.0 / 60)...1440, fallback: 4)
        balloonSeconds = Self.bound(balloonSeconds, 1...60, fallback: 6)
        photoMinutes = Self.bound(photoMinutes, 1...10080, fallback: 60)
        photoSeconds = Self.bound(photoSeconds, 2...120, fallback: 10)
        quietStart = min(23, max(0, quietStart))
        quietEnd = min(23, max(0, quietEnd))
        photos = photos.filter { !$0.contains("/") && !$0.contains("\\") && !$0.hasPrefix(".") }
        if mode == .hidden { mode = .walk }
    }

    private static func bound(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
    }
}

enum AppFiles {
    static var root: URL {
        if let override = ProcessInfo.processInfo.environment["PETBITTY_DATA_DIR"], override.hasPrefix("/") {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Petbitty", isDirectory: true)
    }
    static var photos: URL { root.appendingPathComponent("Photos", isDirectory: true) }
    static var characters: URL { root.appendingPathComponent("Characters", isDirectory: true) }
    static var settings: URL { root.appendingPathComponent("settings.json") }
}
