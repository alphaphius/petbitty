import Foundation

/// Advances an ordered clip using elapsed time, preserving fractional frame time.
public struct AnimationTimeline {
    public private(set) var position = 0
    public private(set) var isComplete = false
    public private(set) var completedCycles = 0
    public var frameIndex: Int { frames[position] }

    private let frames: [Int]
    private let endpoints: [Double]
    private let duration: Double
    private let loop: Bool
    private var phase: Double = 0

    public init(frames: [Int], durations: [Double], loop: Bool) {
        self.frames = frames.isEmpty ? [0] : frames.map { max(0, $0) }
        self.loop = loop
        var endpoints: [Double] = []
        var total: Double = 0
        for index in self.frames.indices {
            let proposed = index < durations.count ? durations[index] : 0.125
            let valid = proposed.isFinite && proposed > 0 ? proposed : 0.125
            total += min(3600, max(0.000001, valid))
            endpoints.append(total)
        }
        self.endpoints = endpoints
        duration = total
    }

    public mutating func advance(by elapsed: Double, rate: Double = 1) {
        guard !isComplete, elapsed.isFinite, elapsed > 0, rate.isFinite, rate > 0 else { return }
        let product = elapsed * rate
        let delta = product.isFinite ? product : Double.greatestFiniteMagnitude
        let epsilon = min(0.000000001, duration * 0.000000000001)
        if !loop {
            if delta >= duration - phase - epsilon {
                phase = duration
                position = frames.count - 1
                completedCycles = 1
                isComplete = true
                return
            }
            phase += delta
        } else {
            // Skip whole cycles arithmetically; even a multi-year delay is O(frame count).
            let wholeCycles = floor(delta / duration)
            addCycles(wholeCycles)
            phase += delta.truncatingRemainder(dividingBy: duration)
            if phase >= duration - epsilon {
                phase = max(0, phase - duration)
                addCycles(1)
            }
        }
        position = endpoints.firstIndex(where: { phase < $0 - epsilon }) ?? frames.count - 1
    }

    public mutating func reset() {
        phase = 0
        position = 0
        isComplete = false
        completedCycles = 0
    }

    private mutating func addCycles(_ count: Double) {
        guard count > 0 else { return }
        let remaining = Int.max - completedCycles
        if count >= Double(remaining) {
            completedCycles = Int.max
        } else {
            completedCycles += Int(count)
        }
    }
}
