import Foundation

/// Schedules semantic actions and their artwork transitions at complete clip boundaries.
public struct ActionDirector {
    public private(set) var action: AnimationName
    public private(set) var clip: SpriteClip
    public private(set) var requestedAction: AnimationName?
    public private(set) var usesTransitionAtlas = false
    public private(set) var transitionFrom: AnimationName?
    public private(set) var transitionTo: AnimationName?
    public var isTransitioning: Bool { transitionTo != nil }
    public var frameIndex: Int { timeline.frameIndex }

    private var pack: SpritePack
    private var timeline: AnimationTimeline

    public init(pack: SpritePack, action: AnimationName = .idle) {
        self.pack = pack
        let available = Self.available(action, in: pack)
        self.action = available
        let clip = Self.actionClip(available, in: pack)
        self.clip = clip
        timeline = AnimationTimeline(frames: clip.frames, durations: clip.durations, loop: clip.loop)
    }

    public mutating func reset(pack: SpritePack, action: AnimationName = .idle) {
        self = Self(pack: pack, action: action)
    }

    public mutating func request(_ target: AnimationName) {
        let available = Self.available(target, in: pack)
        if !isTransitioning && available == action && pack.transition(from: action, to: action) == nil {
            requestedAction = nil
        } else {
            requestedAction = available
        }
    }

    public mutating func cancelPendingRequest() {
        requestedAction = nil
    }

    public mutating func advance(by elapsed: Double, rate: Double = 1) {
        guard elapsed.isFinite, elapsed > 0, rate.isFinite, rate > 0 else { return }
        let previousCycles = timeline.completedCycles
        timeline.advance(by: elapsed, rate: rate)
        guard timeline.isComplete || timeline.completedCycles > previousCycles else { return }

        if let destination = transitionTo {
            enter(destination)
            return
        }
        if let target = requestedAction {
            let next: AnimationName = action != .idle && target != .idle && target != action ? .idle : target
            startTransition(to: next)
        } else if !clip.loop && action != .idle {
            startTransition(to: .idle)
        } else if timeline.completedCycles == Int.max {
            // A counter saturated by a huge delay must still detect future boundaries.
            timeline.reset()
        }
    }

    private mutating func enter(_ destination: AnimationName) {
        action = destination
        transitionFrom = nil
        transitionTo = nil
        usesTransitionAtlas = false
        if requestedAction == destination { requestedAction = nil }
        replaceClip(Self.actionClip(destination, in: pack))
    }

    private mutating func startTransition(to destination: AnimationName) {
        let result = transitionClip(to: destination)
        guard let transition = result?.clip else {
            enter(destination)
            return
        }
        transitionFrom = action
        transitionTo = destination
        usesTransitionAtlas = result?.external ?? false
        var oneShot = transition
        oneShot.loop = false
        replaceClip(oneShot)
    }

    private mutating func replaceClip(_ clip: SpriteClip) {
        self.clip = clip
        timeline = AnimationTimeline(frames: clip.frames, durations: clip.durations, loop: clip.loop)
    }

    private func transitionClip(to destination: AnimationName) -> (clip: SpriteClip, external: Bool)? {
        if let explicit = pack.transition(from: action, to: destination) {
            return (explicit, pack.transitionImage != nil)
        }
        if action == .idle && destination == .walk,
           var reversed = pack.transition(from: .walk, to: .idle) {
            reversed.frames.reverse()
            reversed.durations.reverse()
            return (reversed, pack.transitionImage != nil)
        }
        let waking = action == .sleep && destination == .idle
        let sleeping = action == .idle && destination == .sleep
        if (waking || sleeping), let row = pack.actions[AnimationName.stretch.rawValue] {
            let frames = waking ? Array(0..<pack.columns) : Array((0..<pack.columns).reversed())
            return (SpriteClip(row: row, frames: frames,
                               durations: Array(repeating: 1 / Double(pack.columns), count: pack.columns), loop: false), false)
        }
        return nil
    }

    private static func available(_ action: AnimationName, in pack: SpritePack) -> AnimationName {
        pack.actions[action.rawValue] != nil || pack.clips?[action.rawValue] != nil ? action : .idle
    }

    private static func actionClip(_ action: AnimationName, in pack: SpritePack) -> SpriteClip {
        var clip = pack.clip(for: action)
        if action == .play || action == .stretch { clip.loop = false }
        return clip
    }
}
