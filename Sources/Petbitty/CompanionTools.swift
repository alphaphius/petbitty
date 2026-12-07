import Foundation

public enum CompanionEventKind: String, Codable, CaseIterable, Sendable {
    case system, photo, weather, reminder, calendar, focus, wellness, interaction, tip, alert, download, music, rule
}

public struct CompanionEvent: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var kind: CompanionEventKind
    public var priority: Int
    public var createdAt: Date
    public var validUntil: Date
    public var duration: Double
    public var key: String
    public var photo: String?
    public var link: URL?
    public var manual: Bool
    public var reaction: AnimationName?
    public init(text: String, kind: CompanionEventKind, priority: Int = 20, createdAt: Date = Date(), duration: Double = 6,
                key: String? = nil, photo: String? = nil, link: URL? = nil, manual: Bool = false, reaction: AnimationName? = nil) {
        id = UUID(); self.text = String(text.prefix(400)); self.kind = kind; self.priority = priority
        self.createdAt = createdAt; validUntil = createdAt.addingTimeInterval(priority >= 60 ? 86400 : 900)
        self.duration = duration.isFinite ? min(120, max(1, duration)) : 6
        self.key = key ?? id.uuidString; self.photo = photo; self.link = link; self.manual = manual
        self.reaction = reaction
    }
}

public struct CompanionBalloonQueue: Sendable {
    private var pending: [CompanionEvent] = []
    private var deliveries: [Date] = []
    public init() {}
    public var count: Int { pending.count }
    public mutating func enqueue(_ event: CompanionEvent) {
        guard !event.text.isEmpty || event.photo != nil, !pending.contains(where: { $0.id == event.id }) else { return }
        if let index = pending.firstIndex(where:{ $0.key == event.key }) {
            guard event.createdAt >= pending[index].createdAt else { return }
            pending[index] = event
        } else { pending.append(event) }
        pending.sort { $0.priority == $1.priority ? $0.createdAt < $1.createdAt : $0.priority > $1.priority }
        if pending.count > 50 { pending.removeLast(pending.count - 50) }
    }
    public mutating func removeAll() { pending.removeAll() }
    public mutating func remove(kind: CompanionEventKind) { pending.removeAll { $0.kind == kind } }
    public mutating func remove(where predicate: (CompanionEvent) -> Bool) { pending.removeAll(where:predicate) }
    public mutating func next(at now: Date, allowed: Bool, routineAllowed: Bool, maximumPerHour: Int) -> CompanionEvent? {
        pending.removeAll { $0.validUntil <= now }
        deliveries.removeAll { now.timeIntervalSince($0) >= 3600 }
        guard let index = pending.firstIndex(where: { event in
            event.manual || (allowed && (routineAllowed || event.priority >= 60) && (maximumPerHour <= 0 || event.priority >= 80 || deliveries.count < maximumPerHour))
        }) else { return nil }
        let event = pending.remove(at: index)
        if !event.manual { deliveries.append(now) }
        return event
    }
}

public enum CompanionProfile: String, Codable, CaseIterable, Sendable {
    case normal, focus, relax, meeting, presentation
    public var title: String { rawValue.capitalized }
    public var hidesCharacter: Bool { self == .meeting || self == .presentation }
    public var silencesRoutine: Bool { self == .focus || hidesCharacter }
}

public struct CompanionFocus: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case idle, work, rest }
    public enum Completion: String, Sendable { case workComplete, breakComplete }
    public var phase: Phase = .idle
    public var deadline: Date?
    public var pausedRemaining: Double?
    public var workMinutes = 25.0
    public var breakMinutes = 5.0
    public init() {}
    public var isPaused: Bool { pausedRemaining != nil }
    public var isWorking: Bool { phase == .work }
    public func remaining(at date: Date) -> Double { max(0, pausedRemaining ?? deadline?.timeIntervalSince(date) ?? 0) }
    public mutating func start(at date: Date, workMinutes: Double, breakMinutes: Double) {
        self.workMinutes = workMinutes.isFinite ? min(240, max(1, workMinutes)) : 25
        self.breakMinutes = breakMinutes.isFinite ? min(120, max(1, breakMinutes)) : 5
        phase = .work; pausedRemaining = nil; deadline = date.addingTimeInterval(self.workMinutes * 60)
    }
    public mutating func pause(at date: Date) { guard phase != .idle, !isPaused else { return }; pausedRemaining = remaining(at: date); deadline = nil }
    public mutating func resume(at date: Date) { guard let pausedRemaining else { return }; deadline = date.addingTimeInterval(pausedRemaining); self.pausedRemaining = nil }
    public mutating func cancel() { phase = .idle; deadline = nil; pausedRemaining = nil }
    public mutating func advance(at date: Date) -> Completion? {
        guard !isPaused, let deadline, date >= deadline else { return nil }
        if phase == .work { phase = .rest; self.deadline = date.addingTimeInterval(breakMinutes * 60); return .workComplete }
        cancel(); return .breakComplete
    }
}

public struct CompanionReminder: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var due: Date
    public var repeatSeconds: Double?
    public var enabled = true
    public init(text: String, due: Date, repeatSeconds: Double? = nil) {
        self.text = String(text.prefix(280)); self.due = due
        self.repeatSeconds = repeatSeconds.flatMap { $0.isFinite && $0 >= 1 ? min(31_536_000, $0) : nil }
    }
    public mutating func takeDue(at now: Date) -> Bool {
        guard enabled, now >= due else { return false }
        if let seconds = repeatSeconds, seconds.isFinite, seconds >= 1 {
            due = due.addingTimeInterval((floor(now.timeIntervalSince(due) / seconds) + 1) * seconds)
        } else { enabled = false }
        return true
    }
}

public struct CompanionTask: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var createdAt = Date()
    public var completedAt: Date?
    public init(text: String) { self.text = String(text.prefix(280)) }
}
public struct CompanionNote: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public init(text: String) { self.text = String(text.prefix(400)) }
}
public struct CompanionMood: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var date: Date
    public var feeling: String
    public init(feeling: String, date: Date = Date()) { self.feeling = String(feeling.prefix(40)); self.date = date }
}
public struct CompanionClock: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var city: String
    public var timeZone: String
    public init(city: String, timeZone: String) { self.city = String(city.prefix(80)); self.timeZone = timeZone }
    public func display(at date: Date) -> String {
        guard let zone = TimeZone(identifier: timeZone) else { return "Unavailable" }
        let formatter = DateFormatter(); formatter.timeZone = zone; formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "EEE HH:mm"
        return "\(city) · \(formatter.string(from: date))"
    }
}
public struct CompanionQuickAction: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case openURL, shortcut }
    public var id = UUID()
    public var title: String
    public var kind: Kind
    public var value: String
    public init(title: String, kind: Kind, value: String) { self.title = String(title.prefix(80)); self.kind = kind; self.value = String(value.prefix(2048)) }
    public var destination: URL? {
        if kind == .shortcut {
            var url = URLComponents(); url.scheme = "shortcuts"; url.host = "run-shortcut"; url.queryItems = [URLQueryItem(name: "name", value: value)]
            return value.isEmpty ? nil : url.url
        }
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(), ["https", "http", "file"].contains(scheme) else { return nil }
        return url
    }
}
public struct CompanionRule: Codable, Equatable, Identifiable, Sendable {
    public enum Trigger: String, Codable, CaseIterable, Sendable { case batteryBelow, cpuAbove, diskBelow, focusStarted, focusComplete, rain, location, hour }
    public enum Action: String, Codable, CaseIterable, Sendable { case message, profile, shortcut, photo }
    public var id = UUID()
    public var enabled = true
    public var trigger: Trigger
    public var threshold: Double
    public var action: Action
    public var value: String
    public var cooldownMinutes = 30.0
    public var conditionText: String?
    public var lastTriggered: Date?
    public init(trigger: Trigger, threshold: Double = 20, action: Action = .message, value: String) {
        self.trigger = trigger; self.threshold = threshold; self.action = action; self.value = String(value.prefix(400))
    }
    public mutating func fireIfEligible(active: Bool, at now: Date) -> Bool {
        guard enabled, active, isValid(), now.timeIntervalSince(lastTriggered ?? .distantPast) >= max(60, (cooldownMinutes.isFinite ? cooldownMinutes : 30) * 60) else { return false }
        lastTriggered = now; return true
    }
    public func isValid(photoNames: [String]? = nil) -> Bool {
        guard threshold.isFinite, cooldownMinutes.isFinite, (1...10080).contains(cooldownMinutes), !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, value.count <= 400 else { return false }
        if trigger == .hour && !(0...23).contains(threshold) { return false }
        if trigger == .hour && threshold.rounded() != threshold { return false }
        if [.batteryBelow,.cpuAbove].contains(trigger) && !(0...100).contains(threshold) { return false }
        if trigger == .diskBelow && !(0...100000).contains(threshold) { return false }
        if trigger == .location && conditionText?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty != false { return false }
        if action == .profile { return CompanionProfile(rawValue:value) != nil }
        if action == .photo { return !value.contains("/") && !value.contains("\\") && !value.hasPrefix(".") && (photoNames?.contains(value) ?? true) }
        return true
    }
}
public struct CompanionExtension: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var messages: [String]
    public var intervalMinutes: Double
    public var enabled: Bool
    public init(id: String, name: String, messages: [String], intervalMinutes: Double = 60, enabled: Bool = true) {
        self.id = id; self.name = name; self.messages = messages; self.intervalMinutes = intervalMinutes; self.enabled = enabled
    }
    public var isValid: Bool {
        !id.isEmpty && id.count <= 80 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        && !name.isEmpty && name.count <= 80 && (1...100).contains(messages.count) && messages.allSatisfy { !$0.isEmpty && $0.count <= 400 }
        && intervalMinutes.isFinite && (1...10080).contains(intervalMinutes)
    }
}
