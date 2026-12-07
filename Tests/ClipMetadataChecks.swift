import Foundation

@main struct ClipMetadataChecks {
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
        // A legacy import has no optional metadata and only the required actions.
        let legacy: [String: Any] = ["id": "test", "name": "Test", "image": "sprite.png",
                                     "columns": 8, "rows": 7, "fps": 8,
                                     "actions": ["walk": 0, "idle": 1]]
        func decode(_ values: [String: Any]) throws -> SpritePack {
            try SpritePack.decode(JSONSerialization.data(withJSONObject: values))
        }
        func rejects(_ key: String, _ value: Any, _ name: String) throws {
            var values = legacy
            values[key] = value
            let bytes = try JSONSerialization.data(withJSONObject: values)
            do {
                _ = try SpritePack.decode(bytes)
                print("FAIL: \(name)")
                exit(1)
            } catch {
                count += 1
                print("PASS: \(name)")
            }
        }
        let old = try decode(legacy)
        check(old.clips == nil && old.transitions == nil && old.transitionImage == nil && old.speedMultiplier == nil, "Old packs need no new fields")
        let restored = try SpritePack.decode(JSONEncoder().encode(old))
        check(restored == old, "Old pack survives roundtrip")
        let walk = old.clip(for: .walk)
        check(walk.row == 0 && walk.frames == [0, 1, 2, 3, 4, 5, 6, 7] && walk.loop,
              "Old walk retains every source frame in order")
        check(walk.durations.allSatisfy { abs($0 - 0.125) < 0.0001 }, "Default walk preserves legacy eight FPS timing")
        let idle = old.clip(for: .idle)
        check(idle.row == 1 && idle.loop && (idle.durations.max() ?? 0) >= 0.5,
              "Idle holds breathing and blink poses")
        check(Set(idle.durations).count > 1 && idle.durations.reduce(0, +) > walk.durations.reduce(0, +),
              "Idle rhythm is varied and slower than walking")
        check(old.clip(for: .sleep).row == 1 && old.clip(for: .sleep).loop && old.clip(for: .sleep).durations.allSatisfy { $0 >= 0.3 },
              "Missing sleep falls back to idle row with slow timing")
        for action in [AnimationName.eat, .groom] {
            let clip = old.clip(for: action)
            check(clip.loop && Set(clip.durations).count > 1 && clip.durations.reduce(0, +) > 0.8,
                  "\(action.rawValue) uses moderate varied holds")
        }
        check(!old.clip(for: .play).loop && !old.clip(for: .stretch).loop, "Play and stretch finish once")
        check(old.transition(from: .idle, to: .sleep) == nil, "Legacy packs never invent transition rows")
        for (fps, expectedWalk, expectedIdle, expectedSleep) in [(4.0, 0.25, 1.4, 0.64), (20.0, 0.05, 0.28, 0.128)] {
            var timedValues = legacy
            timedValues["fps"] = fps
            let timed = try decode(timedValues)
            check(timed.clip(for: .walk).durations.allSatisfy { abs($0 - expectedWalk) < 0.0001 },
                  "Legacy \(fps) FPS walking honors imported speed")
            check(abs(timed.clip(for: .idle).durations[0] - expectedIdle) < 0.0001
                  && abs(timed.clip(for: .sleep).durations[0] - expectedSleep) < 0.0001,
                  "Legacy \(fps) FPS scales slower action holds")
            timedValues["clips"] = ["walk": ["row": 0, "frames": [0, 1], "durations": [0.1, 0.2], "loop": true]]
            let overridden = try decode(timedValues)
            check(overridden.clip(for: .walk).durations == [0.1, 0.2], "Explicit timing overrides \(fps) FPS")
        }
        for columns in [1, 3, 8, 32] {
            var values = legacy
            values["columns"] = columns
            let pack = try decode(values)
            for action in AnimationName.allCases {
                let clip = pack.clip(for: action)
                check(clip.frames.count == columns && clip.frames.allSatisfy { (0..<columns).contains($0) }
                      && clip.frames.count == clip.durations.count, "\(columns)-column \(action.rawValue) stays in bounds")
            }
        }
        let custom: [String: Any] = ["row": 6, "frames": [5, 2, 2, 7], "durations": [0.02, 0.3, 10.0, 0.1], "loop": false]
        var values = legacy
        values["clips"] = ["idle": custom]
        values["transitions"] = ["idle>sleep": custom]
        values["transitionImage"] = "transitions.png"
        values["speedMultiplier"] = 0.25
        let pack = try decode(values)
        let expected = SpriteClip(row: 6, frames: [5, 2, 2, 7], durations: [0.02, 0.3, 10, 0.1], loop: false)
        check(pack.clip(for: .idle) == expected, "Explicit clip preserves row, source order, repeats and holds")
        check(pack.clip(for: .walk).row == 0 && pack.clip(for: .walk).loop, "Unconfigured action still falls back independently")
        check(pack.transition(from: .idle, to: .sleep) == expected && pack.transition(from: .sleep, to: .idle) == nil,
              "Transitions use explicit directional action keys")
        check(pack.speedMultiplier == 0.25, "Walking personality multiplier decodes")
        check(pack.transitionImage == "transitions.png", "Separate transition image decodes")
        let roundtrip = try SpritePack.decode(JSONEncoder().encode(pack))
        check(roundtrip == pack, "Configured metadata survives roundtrip")
        var malformed = custom
        malformed["durations"] = [0.1]
        try rejects("clips", ["walk": malformed], "Mismatched clip timing rejected")
        for row in [-1, 7] {
            malformed = custom; malformed["row"] = row
            try rejects("clips", ["walk": malformed], "Out-of-range clip row \(row) rejected")
        }
        for frames in [[], [-1], [8], Array(repeating: 0, count: 129)] {
            malformed = custom; malformed["frames"] = frames
            malformed["durations"] = Array(repeating: 0.1, count: frames.count)
            try rejects("clips", ["walk": malformed], "Invalid source frames \(frames.count) rejected")
        }
        for duration in [-1.0, 0.0, 0.019, 10.001] {
            malformed = custom; malformed["durations"] = Array(repeating: duration, count: 4)
            try rejects("clips", ["walk": malformed], "Unsafe hold duration \(duration) rejected")
        }
        try rejects("clips", ["wave": custom], "Unknown clip action rejected")
        for filename in ["../outside.png", "nested/image.png", "..\\outside.png", ".hidden.png", ""] {
            try rejects("transitionImage", filename, "Unsafe transition image \(filename) rejected")
        }
        for key in ["idle/sleep", "idle>sleep>walk", ">sleep", "idle>", "wave>sleep", "idle>../sleep"] {
            try rejects("transitions", [key: custom], "Unsafe transition key \(key) rejected")
        }
        malformed = custom; malformed["row"] = 7
        try rejects("transitions", ["idle>sleep": malformed], "Transition clip bounds validated")
        for multiplier in [-1.0, 0, 0.099, 2.001] {
            try rejects("speedMultiplier", multiplier, "Unsafe speed multiplier \(multiplier) rejected")
        }
        for multiplier in [0.1, 2.0] {
            values = legacy; values["speedMultiplier"] = multiplier
            let boundary = try decode(values)
            check(boundary.speedMultiplier == multiplier, "Allowed speed boundary \(multiplier) retained")
        }
        // JSON itself cannot carry NaN/Infinity. Overflow literals must not bypass finite checks.
        let overflow = #"{"id":"test","name":"Test","image":"sprite.png","columns":8,"rows":7,"fps":8,"actions":{"walk":0,"idle":1},"clips":{"walk":{"row":0,"frames":[0],"durations":[1e400],"loop":true}}}"#
        do {
            _ = try SpritePack.decode(Data(overflow.utf8))
            print("FAIL: Nonfinite duration accepted"); exit(1)
        } catch { count += 1; print("PASS: Nonfinite duration rejected") }
        print("\(count) clip metadata checks passed")
    }
}
