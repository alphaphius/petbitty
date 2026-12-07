import Foundation

@main
struct AnimationChecks {
    static var checks = 0

    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        if !condition() {
            print("FAIL: \(message)")
            exit(1)
        }
    }

    static func near(_ actual: Double, _ expected: Double, _ tolerance: Double = 0.000001) -> Bool {
        actual.isFinite && abs(actual - expected) <= tolerance
    }

    static func main() {
        // Dropping fractional elapsed time or treating source indices as sequence positions breaks these.
        var clip = AnimationTimeline(frames: [2, 5, 1], durations: [0.1, 0.2, 0.3], loop: true)
        check(clip.frameIndex == 2 && clip.position == 0, "timeline starts at first source frame")
        clip.advance(by: 0.1)
        check(clip.frameIndex == 5 && clip.position == 1, "exact duration advances to next frame")
        clip.advance(by: 0.15)
        check(clip.frameIndex == 5, "variable duration retains intermediate frame")
        clip.advance(by: 0.06)
        check(clip.frameIndex == 1, "fractional remainder carries into following updates")
        clip.advance(by: 0.29)
        check(clip.position == 0 && clip.completedCycles == 1, "exact complete cycle wraps once")
        clip.advance(by: 1.25)
        check(clip.position == 0 && clip.completedCycles == 3, "large updates skip complete cycles and retain remainder")
        clip.advance(by: 0.025, rate: 2)
        check(clip.position == 1, "rate scales elapsed without discarding remainder")
        clip.reset()
        check(clip.position == 0 && clip.completedCycles == 0 && !clip.isComplete, "reset restores timeline origin")
        clip.advance(by: .nan)
        clip.advance(by: -10)
        clip.advance(by: 5, rate: .infinity)
        check(clip.position == 0, "invalid time and rate leave timeline unchanged")
        clip.advance(by: 1e300)
        check((0...2).contains(clip.position) && clip.completedCycles > 0, "very long elapsed remains bounded")

        var once = AnimationTimeline(frames: [3, 4], durations: [0.1, 0.2], loop: false)
        once.advance(by: 0.1)
        check(once.frameIndex == 4 && !once.isComplete, "one-shot keeps final frame for its duration")
        once.advance(by: 0.2)
        check(once.frameIndex == 4 && once.isComplete && once.completedCycles == 1, "one-shot completes at its endpoint")
        once.advance(by: 100)
        check(once.frameIndex == 4 && once.completedCycles == 1, "completed one-shot never wraps")
        var fallback = AnimationTimeline(frames: [], durations: [], loop: true)
        fallback.advance(by: 1)
        check(fallback.frameIndex == 0 && fallback.position == 0, "empty clip has safe still fallback")
        var repaired = AnimationTimeline(frames: [0, 1, 2], durations: [.nan, -1], loop: true)
        repaired.advance(by: 1)
        check((0...2).contains(repaired.position), "malformed durations receive finite positive fallback")

        // Instant speed changes, discarded elapsed, or perpetual drift on Stay break these.
        var walker = SmoothEdgeWalker(progress: 0.25, direction: 1)
        walker.advance(elapsed: 1.0 / 60, targetSpeed: 100, travel: 1000, walking: true)
        check(walker.velocity > 0 && walker.velocity < 100, "start eases from rest")
        check(walker.progress > 0.25 && walker.progress < 0.252, "start movement is continuous")
        for _ in 0..<120 { walker.advance(elapsed: 1.0 / 60, targetSpeed: 100, travel: 1000, walking: true) }
        check(near(walker.velocity, 100, 1), "walker reaches selected speed")
        walker.advance(elapsed: 1.0 / 60, targetSpeed: 30, travel: 1000, walking: true)
        check(walker.velocity > 30 && walker.velocity < 100, "speed changes ease rather than jump")
        walker.advance(elapsed: 1.0 / 60, targetSpeed: 30, travel: 1000, walking: false)
        check(walker.velocity > 0 && walker.velocity < 90, "Stay initially eases to rest")
        for _ in 0..<120 { walker.advance(elapsed: 1.0 / 60, targetSpeed: 30, travel: 1000, walking: false) }
        let stopped = walker.progress
        for _ in 0..<120 { walker.advance(elapsed: 1.0 / 60, targetSpeed: 30, travel: 1000, walking: false) }
        check(walker.velocity == 0 && near(walker.progress, stopped), "Stay settles without indefinite drift")

        var largeStep = SmoothEdgeWalker(progress: 0.25, direction: 1)
        var smallStep = largeStep
        largeStep.advance(elapsed: 1, targetSpeed: 80, travel: 1000, walking: true)
        for _ in 0..<60 { smallStep.advance(elapsed: 1.0 / 60, targetSpeed: 80, travel: 1000, walking: true) }
        check(near(largeStep.progress, smallStep.progress, 0.0001), "small and large deltas give consistent displacement")
        check(near(largeStep.velocity, smallStep.velocity, 0.1), "small and large deltas give consistent velocity")

        var edge = SmoothEdgeWalker(progress: 0.98, direction: 1)
        var sawTurn = false
        var flips = 0
        var lastDirection = edge.direction
        var turnFrames = 0
        for _ in 0..<300 {
            edge.advance(elapsed: 1.0 / 120, targetSpeed: 100, travel: 300, walking: true)
            check(edge.progress.isFinite && (0...1).contains(edge.progress), "edge stays on visible travel")
            check(edge.speedFraction.isFinite && (0...1).contains(edge.speedFraction), "speed fraction is normalized")
            if let turn = edge.turnProgress {
                sawTurn = true
                turnFrames += 1
                check((0...1).contains(turn) && edge.velocity == 0, "turn holds at boundary with stopped velocity")
            }
            if edge.direction != lastDirection { flips += 1; lastDirection = edge.direction }
        }
        check(sawTurn && turnFrames >= 35, "boundary turn takes a visible fraction of a second")
        check(flips == 1 && edge.direction == -1 && edge.progress < 0.9, "one stable turn continues inward")
        edge.advance(elapsed: 1e300, targetSpeed: 1e300, travel: 0.001, walking: true)
        check(edge.progress.isFinite && (0...1).contains(edge.progress) && edge.velocity.isFinite, "long stalls cannot escape bounds or produce infinite velocity")
        // Ignoring a configured duration or changing an active turn's clock breaks these.
        var customTurn = SmoothEdgeWalker(progress: 1, direction: 1)
        customTurn.advance(elapsed: 1.0 / 120, targetSpeed: 100, travel: 300, walking: true, turnDuration: 1)
        check(customTurn.turnProgress == 0, "custom turn begins at the artwork origin")
        customTurn.advance(elapsed: 0.25, targetSpeed: 100, travel: 300, walking: true, turnDuration: 1)
        check(near(customTurn.turnProgress ?? -1, 0.25) && customTurn.direction == 1, "one-second turn retains incoming direction in first half")
        customTurn.advance(elapsed: 0.25, targetSpeed: 100, travel: 300, walking: true, turnDuration: 1)
        check(near(customTurn.turnProgress ?? -1, 0.5) && customTurn.direction == -1, "custom turn reverses at its chosen midpoint")
        customTurn.advance(elapsed: 0.25, targetSpeed: 100, travel: 300, walking: true, turnDuration: 0.1)
        check(near(customTurn.turnProgress ?? -1, 0.75) && customTurn.velocity == 0, "duration changes do not jump an active turn")
        customTurn.advance(elapsed: 0.25, targetSpeed: 100, travel: 300, walking: true, turnDuration: 0.1)
        check(customTurn.turnProgress == nil && customTurn.direction == -1 && customTurn.progress == 1, "custom turn completes at original duration before moving inward")
        var boundedTurn = SmoothEdgeWalker(progress: 1)
        boundedTurn.advance(elapsed: 1.0 / 120, targetSpeed: 100, travel: 300, walking: true, turnDuration: 1e300)
        boundedTurn.advance(elapsed: 1, targetSpeed: 100, travel: 300, walking: true)
        check(near(boundedTurn.turnProgress ?? -1, 1.0 / 1280), "oversized duration uses a finite supported upper bound")
        var invalidDuration = SmoothEdgeWalker(progress: 1)
        invalidDuration.advance(elapsed: 1.0 / 120, targetSpeed: 100, travel: 300, walking: true, turnDuration: .nan)
        invalidDuration.advance(elapsed: 0.175, targetSpeed: 100, travel: 300, walking: true)
        check(near(invalidDuration.turnProgress ?? -1, 0.5), "invalid duration receives the default finite turn clock")
        var invalid = SmoothEdgeWalker(progress: .nan, direction: .nan)
        invalid.advance(elapsed: .infinity, targetSpeed: .nan, travel: .nan, walking: true)
        check(invalid.progress.isFinite && invalid.direction.isFinite && invalid.velocity.isFinite, "invalid motion inputs are safe")
        invalid.advance(elapsed: 1, targetSpeed: 100, travel: 0, walking: true)
        check(invalid.velocity == 0 && (0...1).contains(invalid.progress), "zero travel remains stationary")
        print("PASS: \(checks) animation and smooth motion checks")
    }
}
