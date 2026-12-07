import Foundation

public struct DashboardHold {
    private var began: Double?
    private var fired = false
    private var activeDuration: Double?
    public static let durationRange = 0.5...5.0
    public static func normalizedDuration(_ duration: Double) -> Double {
        duration.isFinite ? min(durationRange.upperBound, max(durationRange.lowerBound, duration)) : 2
    }
    public init() {}
    public mutating func update(pressed: Bool, at time: Double, duration: Double = 2) -> Bool {
        guard pressed, time.isFinite else { began = nil; fired = false; return false }
        guard !fired else { return false }
        let duration = Self.normalizedDuration(duration)
        if began == nil || time < began! || activeDuration != duration {
            began = time
            activeDuration = duration
        }
        guard time - began! + 1e-9 >= duration else { return false }
        fired = true; return true
    }
}
public enum DashboardChord: String, Codable, CaseIterable {
    case optionCommand, controlOption, controlCommand
    public var title: String {
        switch self { case .optionCommand: return "⌥ Option + ⌘ Command"; case .controlOption: return "⌃ Control + ⌥ Option"; case .controlCommand: return "⌃ Control + ⌘ Command" }
    }
}
