import Foundation

@main struct ActionDirectorChecks {
    static func main() {
        do { try run() } catch { print("FAIL: \(error.localizedDescription)"); exit(1) }
    }

    private static func run() throws {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            guard condition() else { print("FAIL: \(name)"); exit(1) }
            count += 1
            print("PASS: \(name)")
        }
        let data = Data(#"{"id":"test","name":"Test","image":"sprite.png","columns":4,"rows":8,"fps":8,"actions":{"walk":0,"idle":1,"sleep":2,"eat":3,"groom":4,"play":5,"stretch":6},"clips":{"walk":{"row":0,"frames":[0,1,2,3],"durations":[0.1,0.1,0.1,0.1],"loop":true},"idle":{"row":1,"frames":[0,1,2,3],"durations":[0.1,0.1,0.1,0.1],"loop":true},"sleep":{"row":2,"frames":[0,1,2,3],"durations":[0.1,0.1,0.1,0.1],"loop":true},"eat":{"row":3,"frames":[0,1,2,3],"durations":[0.1,0.1,0.1,0.1],"loop":true},"groom":{"row":4,"frames":[0,1,2,3],"durations":[0.1,0.1,0.1,0.1],"loop":true},"play":{"row":5,"frames":[0,1,2,3],"durations":[0.1,0.1,0.1,0.1],"loop":false},"stretch":{"row":6,"frames":[0,1,2,3],"durations":[0.1,0.1,0.1,0.1],"loop":false}},"transitions":{"walk>idle":{"row":7,"frames":[0,1,2,3],"durations":[0.05,0.1,0.15,0.2],"loop":true},"walk>walk":{"row":7,"frames":[0,2,3],"durations":[0.1,0.1,0.1],"loop":false}},"transitionImage":"transitions.png"}"#.utf8)
        let pack = try SpritePack.decode(data)
        var stridePack = pack
        stridePack.walkCycleDistance = 0.35
        let rate = stridePack.walkPlaybackRate(distance: 7, elapsed: 0.05, displaySize: 100, finishingCycle: false)
        check(abs(rate - 1.6) < 0.001, "Each 35-point stride advances one complete walk cycle")
        check(stridePack.walkPlaybackRate(distance: 0, elapsed: 0.05, displaySize: 100, finishingCycle: false) == 0,
              "A stationary character does not cycle its feet")
        check(stridePack.walkPlaybackRate(distance: 0, elapsed: 0.05, displaySize: 100, finishingCycle: true) > 0,
              "A stopped walker can complete a requested action change")
        var director = ActionDirector(pack: pack, action: .walk)
        director.advance(by: 0.1)
        director.request(.idle)
        check(director.action == .walk && director.frameIndex == 1 && !director.isTransitioning && director.requestedAction == .idle,
              "Request preserves current pose until cycle boundary")
        director.advance(by: 0.29)
        check(!director.isTransitioning && director.frameIndex == 3, "Incomplete walk cycle keeps walking")
        director.advance(by: 0.01)
        check(director.action == .walk && director.isTransitioning && director.clip.row == 7 && director.frameIndex == 0,
              "Walk reaches explicit settling clip at boundary")
        check(director.usesTransitionAtlas && !director.clip.loop && director.transitionFrom == .walk && director.transitionTo == .idle,
              "Transition selects external atlas and always finishes once")
        director.advance(by: 0.05)
        check(director.frameIndex == 1 && director.action == .walk, "Semantic action stays old during transition")
        director.advance(by: 0.45)
        check(director.action == .idle && !director.isTransitioning && !director.usesTransitionAtlas && director.requestedAction == nil,
              "Finished settling commits idle and clears request")
        director.request(.walk)
        director.advance(by: 0.4)
        check(director.isTransitioning && director.frameIndex == 3 && director.usesTransitionAtlas && director.clip.durations == [0.2, 0.15, 0.1, 0.05],
              "Idle to walk reverses settling source order and holds")
        director.advance(by: 0.2)
        check(director.frameIndex == 2, "Reversed transition uses reversed timing")
        director.advance(by: 0.3)
        check(director.action == .walk && !director.isTransitioning, "Reverse settling commits walking")
        director.request(.walk)
        director.advance(by: 0.4)
        check(director.isTransitioning && director.transitionFrom == .walk && director.transitionTo == .walk && director.clip.frames == [0, 2, 3],
              "Same action request can play an explicit edge turn")
        director.advance(by: 0.3)
        check(director.action == .walk && director.requestedAction == nil && !director.isTransitioning, "Edge turn finishes without requeueing")
        director.advance(by: 0.1)
        director.request(.walk)
        director.cancelPendingRequest()
        check(director.frameIndex == 1 && director.requestedAction == nil && !director.isTransitioning,
              "Canceling a pending self transition preserves the exact pose")
        director.advance(by: 0.3)
        check(director.action == .walk && director.frameIndex == 0 && !director.isTransitioning,
              "Canceled walk request retains cycle timing without unwanted edge turn")
        director.request(.idle)
        director.advance(by: 0.4)
        director.advance(by: 0.1)
        director.request(.eat)
        let transitionPose = director.frameIndex
        director.request(.groom)
        check(director.frameIndex == transitionPose && director.transitionTo == .idle && director.requestedAction == .groom,
              "Latest request updates destination without interrupting transition")
        director.advance(by: 0.4)
        check(director.action == .idle && director.requestedAction == .groom && !director.isTransitioning,
              "Transition completes before honoring latest request")
        director.advance(by: 0.4)
        check(director.action == .groom && director.requestedAction == nil, "Latest request starts after intermediate idle cycle")
        director.request(.eat)
        director.advance(by: 0.4)
        check(director.action == .idle && director.requestedAction == .eat, "Unrelated non-idle actions route through idle")
        director.advance(by: 0.4)
        check(director.action == .eat, "Idle route eventually reaches unrelated action")
        director.reset(pack: pack, action: .walk)
        director.request(.idle)
        director.advance(by: 0.4)
        director.advance(by: 0.05)
        director.request(.groom)
        director.cancelPendingRequest()
        check(director.action == .walk && director.frameIndex == 1 && director.isTransitioning
              && director.transitionTo == .idle && director.requestedAction == nil,
              "Canceling a queued action does not interrupt active transition")
        director.advance(by: 0.45)
        director.advance(by: 0.4)
        check(director.action == .idle && !director.isTransitioning && director.requestedAction == nil,
              "Active transition completes without canceled followup action")
        director.reset(pack: pack, action: .sleep)
        director.request(.walk)
        director.advance(by: 0.4)
        check(director.isTransitioning && director.action == .sleep && director.transitionTo == .idle && director.clip.row == 6
              && director.clip.frames == [0, 1, 2, 3] && !director.usesTransitionAtlas,
              "Sleeping walk request first wakes using original stretch artwork")
        check(abs(director.clip.durations.reduce(0, +) - 1) < 0.0001, "Wake transition lasts one second")
        director.advance(by: 1)
        check(director.action == .idle && director.requestedAction == .walk, "Wake completes before walking")
        director.advance(by: 0.4)
        check(director.isTransitioning && director.transitionTo == .walk, "Walking starts through reversed settling after wake")
        director.advance(by: 0.5)
        check(director.action == .walk, "Wake route reaches walking")
        director.reset(pack: pack)
        director.request(.sleep)
        director.advance(by: 0.4)
        check(director.action == .idle && director.isTransitioning && director.clip.frames == [3, 2, 1, 0] && !director.usesTransitionAtlas,
              "Sleep entry reverses original stretch row")
        director.advance(by: 1)
        check(director.action == .sleep && !director.isTransitioning, "Sleep entry completes sleeping action")
        for action in [AnimationName.play, .stretch] {
            director.reset(pack: pack, action: action)
            director.advance(by: 0.39)
            check(director.action == action, "\(action.rawValue) retains final pose until its hold ends")
            director.advance(by: 0.01)
            check(director.action == .idle && !director.isTransitioning, "\(action.rawValue) automatically returns idle")
        }
        director.reset(pack: pack, action: .play)
        director.request(.eat)
        director.advance(by: 0.4)
        check(director.action == .idle && director.requestedAction == .eat, "One-shot finish preserves pending unrelated action")
        director.advance(by: 0.4)
        check(director.action == .eat, "Pending action runs after one-shot idle route")
        director.reset(pack: pack, action: .walk)
        director.advance(by: 0.05)
        director.request(.idle)
        let frozenAction = director.action, frozenClip = director.clip, frozenFrame = director.frameIndex
        check(director.action == frozenAction && director.clip == frozenClip && director.frameIndex == frozenFrame,
              "Without advance the director preserves exact paused pose")
        director.advance(by: 0.35)
        check(director.isTransitioning, "Resume retains pre-pause fractional timing")
        director.reset(pack: pack, action: .walk)
        check(!director.isTransitioning && director.requestedAction == nil && director.frameIndex == 0 && !director.usesTransitionAtlas,
              "Reset removes old transitions and requests")
        director.request(.idle)
        for (elapsed, rate) in [(Double.nan, 1.0), (Double.infinity, 1), (-1, 1), (1, 0), (1, Double.nan)] {
            director.advance(by: elapsed, rate: rate)
        }
        check(director.action == .walk && director.frameIndex == 0 && !director.isTransitioning, "Invalid elapsed time and rates do not change animation")
        director.advance(by: 0.2, rate: 2)
        check(director.isTransitioning, "Playback rate scales time to next boundary")
        director.advance(by: Double.greatestFiniteMagnitude)
        check(director.action == .idle && !director.isTransitioning, "Huge elapsed time consumes only current transition")
        director.reset(pack: pack, action: .walk)
        director.advance(by: Double.greatestFiniteMagnitude)
        director.request(.idle)
        director.advance(by: 0.4)
        check(director.isTransitioning, "Saturated cycle counters do not prevent later action requests")
        var plain = pack
        plain.actions = ["walk": 0, "idle": 1]
        plain.clips = nil
        plain.transitions = nil
        plain.transitionImage = nil
        director.reset(pack: plain, action: .sleep)
        check(director.action == .idle && director.clip.row == 1 && !director.isTransitioning, "Missing optional initial action uses idle safely")
        director.request(.sleep)
        director.advance(by: 100)
        check(director.action == .idle && !director.isTransitioning && director.requestedAction == nil,
              "Missing sleep and stretch never invent wake artwork")
        director.request(.walk)
        director.advance(by: 100)
        check(director.action == .walk && !director.isTransitioning, "Old packs can move without transition metadata")
        director.request(.idle)
        director.request(.walk)
        director.advance(by: 100)
        check(director.action == .walk && director.requestedAction == nil, "Requesting current action cancels pending change without self transition")
        var explicit = pack
        explicit.transitions?["idle>walk"] = SpriteClip(row: 4, frames: [1, 3], durations: [0.1, 0.2], loop: false)
        director.reset(pack: explicit)
        director.request(.walk)
        director.advance(by: 0.4)
        check(director.clip.row == 4 && director.clip.frames == [1, 3], "Explicit idle to walk overrides reversed default")
        print("\(count) action director checks passed")
    }
}
