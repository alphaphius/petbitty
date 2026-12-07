import Foundation

public struct PetRuntime: Sendable {
    public private(set) var mode: PetMode
    public private(set) var hiddenUntil: TimeInterval?
    private var returnMode: PetMode

    public init(mode: PetMode = .walk) {
        self.mode = mode == .hidden ? .walk : mode
        self.returnMode = self.mode
    }

    public mutating func setMode(_ mode: PetMode) {
        self.mode = mode
        hiddenUntil = nil
        if mode != .hidden { returnMode = mode }
    }

    public mutating func hide(for seconds: TimeInterval, now: TimeInterval) {
        if mode != .hidden { returnMode = mode }
        mode = .hidden
        hiddenUntil = now + max(1, seconds.isFinite ? seconds : 1)
    }

    public mutating func tick(now: TimeInterval) {
        if let deadline = hiddenUntil, now >= deadline {
            mode = returnMode
            hiddenUntil = nil
        }
    }
}

public struct BalloonSchedule: Sendable {
    public var interval: TimeInterval
    public var duration: TimeInterval
    public private(set) var nextAt: TimeInterval
    private var expiresAt: TimeInterval = 0

    public init(interval: TimeInterval, duration: TimeInterval, now: TimeInterval) {
        self.interval = max(1, interval)
        self.duration = max(1, duration)
        nextAt = now + max(1, interval)
    }

    public mutating func poll(now: TimeInterval, allowed: Bool) -> Bool {
        guard now >= nextAt else { return false }
        nextAt = now + max(1, interval)
        guard allowed else { return false }
        expiresAt = now + max(1, duration)
        return true
    }

    public func isVisible(now: TimeInterval) -> Bool { now < expiresAt }
}

public enum QuietHours {
    public static func contains(hour: Int, start: Int, end: Int) -> Bool {
        if start == end { return false }
        return start < end ? hour >= start && hour < end : hour >= start || hour < end
    }
}
