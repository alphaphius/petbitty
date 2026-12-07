import Foundation

public struct WeatherConfiguration: Codable, Equatable, Sendable {
    public var enabled = false
    public var city = "Bangkok"
    public var latitude = 13.7563
    public var longitude = 100.5018
    public var contact = ""
    public var intervalMinutes = 60.0
    public var rainAlerts = true
    public var usesLocation = false
    public init() {}
    public var validCoordinates: Bool { latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude) }
}

public struct CompanionData: Codable, Equatable, Sendable {
    public var focus = CompanionFocus()
    public var reminders: [CompanionReminder] = []
    public var tasks: [CompanionTask] = []
    public var notes: [CompanionNote] = []
    public var moods: [CompanionMood] = []
    public var clocks: [CompanionClock] = []
    public var quickActions: [CompanionQuickAction] = []
    public var rules: [CompanionRule] = []
    public var extensions: [CompanionExtension] = []
    public var profile: CompanionProfile = .normal
    public var profileUntil: Date?
    public var maximumBalloonsPerHour = 0
    public var priorityOverrides: [String:Int]?
    public var wellnessEnabled = false
    public var wellnessMinutes = 45.0
    public var tipsEnabled = false
    public var tipMinutes = 60.0
    public var weather = WeatherConfiguration()
    public var calendarEnabled = false
    public var calendarLeadMinutes = 5.0
    public var musicEnabled = false
    public var spotifyEnabled: Bool?
    public var alertsEnabled = false
    public var batteryAlert = 20.0
    public var cpuAlert = 85.0
    public var diskAlertGB = 10.0
    public var downloadFolder: Data?
    public var completedFocus: [Date] = []
    public init() {}
    private enum CodingKeys: String, CodingKey {
        case focus,reminders,tasks,notes,moods,clocks,quickActions,rules,extensions,profile,profileUntil,maximumBalloonsPerHour,priorityOverrides,wellnessEnabled,wellnessMinutes,tipsEnabled,tipMinutes,weather,calendarEnabled,calendarLeadMinutes,musicEnabled,spotifyEnabled,alertsEnabled,batteryAlert,cpuAlert,diskAlertGB,downloadFolder,completedFocus
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        focus = try c.decodeIfPresent(CompanionFocus.self,forKey:.focus) ?? CompanionFocus()
        reminders = try c.decodeIfPresent([CompanionReminder].self,forKey:.reminders) ?? []
        tasks = try c.decodeIfPresent([CompanionTask].self,forKey:.tasks) ?? []
        notes = try c.decodeIfPresent([CompanionNote].self,forKey:.notes) ?? []
        moods = try c.decodeIfPresent([CompanionMood].self,forKey:.moods) ?? []
        clocks = try c.decodeIfPresent([CompanionClock].self,forKey:.clocks) ?? []
        quickActions = try c.decodeIfPresent([CompanionQuickAction].self,forKey:.quickActions) ?? []
        rules = try c.decodeIfPresent([CompanionRule].self,forKey:.rules) ?? []
        extensions = try c.decodeIfPresent([CompanionExtension].self,forKey:.extensions) ?? []
        profile = try c.decodeIfPresent(CompanionProfile.self,forKey:.profile) ?? .normal
        profileUntil = try c.decodeIfPresent(Date.self,forKey:.profileUntil)
        maximumBalloonsPerHour = try c.decodeIfPresent(Int.self,forKey:.maximumBalloonsPerHour) ?? 0
        priorityOverrides = try c.decodeIfPresent([String:Int].self,forKey:.priorityOverrides)
        wellnessEnabled = try c.decodeIfPresent(Bool.self,forKey:.wellnessEnabled) ?? false
        wellnessMinutes = try c.decodeIfPresent(Double.self,forKey:.wellnessMinutes) ?? 45
        tipsEnabled = try c.decodeIfPresent(Bool.self,forKey:.tipsEnabled) ?? false
        tipMinutes = try c.decodeIfPresent(Double.self,forKey:.tipMinutes) ?? 60
        weather = try c.decodeIfPresent(WeatherConfiguration.self,forKey:.weather) ?? WeatherConfiguration()
        calendarEnabled = try c.decodeIfPresent(Bool.self,forKey:.calendarEnabled) ?? false
        calendarLeadMinutes = try c.decodeIfPresent(Double.self,forKey:.calendarLeadMinutes) ?? 5
        musicEnabled = try c.decodeIfPresent(Bool.self,forKey:.musicEnabled) ?? false
        spotifyEnabled = try c.decodeIfPresent(Bool.self,forKey:.spotifyEnabled)
        alertsEnabled = try c.decodeIfPresent(Bool.self,forKey:.alertsEnabled) ?? false
        batteryAlert = try c.decodeIfPresent(Double.self,forKey:.batteryAlert) ?? 20
        cpuAlert = try c.decodeIfPresent(Double.self,forKey:.cpuAlert) ?? 85
        diskAlertGB = try c.decodeIfPresent(Double.self,forKey:.diskAlertGB) ?? 10
        downloadFolder = try c.decodeIfPresent(Data.self,forKey:.downloadFolder)
        completedFocus = try c.decodeIfPresent([Date].self,forKey:.completedFocus) ?? []
        normalize()
    }
    public mutating func normalize() {
        focus.workMinutes = focus.workMinutes.isFinite ? min(240,max(1,focus.workMinutes)) : 25
        focus.breakMinutes = focus.breakMinutes.isFinite ? min(120,max(1,focus.breakMinutes)) : 5
        if focus.phase == .idle { focus.cancel() }
        if let remaining = focus.pausedRemaining { focus.pausedRemaining = remaining.isFinite ? min(14400,max(0,remaining)) : 0 }
        if let deadline = focus.deadline, !deadline.timeIntervalSinceReferenceDate.isFinite || abs(deadline.timeIntervalSinceReferenceDate) > 1e12 { focus.cancel() }
        maximumBalloonsPerHour = min(120,max(0,maximumBalloonsPerHour))
        priorityOverrides = priorityOverrides?.filter { CompanionEventKind(rawValue:$0.key) != nil }.mapValues { min(90,max(10,$0)) }
        wellnessMinutes = wellnessMinutes.isFinite ? min(240,max(1,wellnessMinutes)) : 45
        tipMinutes = tipMinutes.isFinite ? min(1440,max(1,tipMinutes)) : 60
        calendarLeadMinutes = calendarLeadMinutes.isFinite ? min(60,max(1,calendarLeadMinutes)) : 5
        weather.intervalMinutes = weather.intervalMinutes.isFinite ? min(1440,max(30,weather.intervalMinutes)) : 60
        weather.city = String(weather.city.prefix(100)); weather.contact = String(weather.contact.prefix(240))
        reminders = Array(reminders.prefix(200)); tasks = Array(tasks.prefix(500)); notes = Array(notes.prefix(100))
        moods = Array(moods.suffix(1000)); clocks = Array(clocks.filter { TimeZone(identifier:$0.timeZone) != nil }.prefix(20))
        quickActions = Array(quickActions.prefix(50)); rules = Array(rules.prefix(50)); extensions = Array(extensions.filter(\.isValid).prefix(30))
        completedFocus = Array(completedFocus.suffix(1000))
        for index in reminders.indices {
            reminders[index].text = String(reminders[index].text.prefix(280))
            if let seconds = reminders[index].repeatSeconds { reminders[index].repeatSeconds = seconds.isFinite ? min(31_536_000,max(1,seconds)) : nil }
            if !reminders[index].due.timeIntervalSinceReferenceDate.isFinite || abs(reminders[index].due.timeIntervalSinceReferenceDate) > 1e12 { reminders[index].enabled = false; reminders[index].due = Date() }
        }
        for index in rules.indices {
            let upper: Double = rules[index].trigger == .hour ? 23 : rules[index].trigger == .diskBelow ? 100000 : 100
            rules[index].threshold = rules[index].threshold.isFinite ? min(upper,max(0,rules[index].threshold)) : 20
            rules[index].cooldownMinutes = rules[index].cooldownMinutes.isFinite ? min(10080,max(1,rules[index].cooldownMinutes)) : 30
        }
        batteryAlert = batteryAlert.isFinite ? min(100,max(1,batteryAlert)) : 20
        cpuAlert = cpuAlert.isFinite ? min(100,max(1,cpuAlert)) : 85
        diskAlertGB = diskAlertGB.isFinite ? min(10000,max(1,diskAlertGB)) : 10
    }
}
