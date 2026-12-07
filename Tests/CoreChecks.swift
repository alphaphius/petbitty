import Foundation
import CoreGraphics

@main struct CoreChecks {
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
        var walker = EdgeWalker(progress: 0.9, direction: 1, travel: 1)
        walker.advance(distance: 0.2, mode: .walk)
        check(abs(walker.progress - 0.9) < 0.00001 && walker.direction == -1, "Reverse at edge")
        walker.advance(distance: 4, mode: .stay)
        check(abs(walker.progress - 0.9) < 0.00001, "Stay keeps position")
        var runtime = PetRuntime(mode: .stay)
        runtime.hide(for: 600, now: 100)
        runtime.tick(now: 699)
        check(runtime.mode == .hidden, "Hidden before deadline")
        runtime.tick(now: 700)
        check(runtime.mode == .stay && runtime.hiddenUntil == nil, "Returns to previous mode")
        runtime.hide(for: 30, now: 700)
        runtime.setMode(.walk)
        runtime.tick(now: 800)
        check(runtime.mode == .walk && runtime.hiddenUntil == nil, "Manual mode cancels hide")
        var schedule = BalloonSchedule(interval: 60, duration: 5, now: 0)
        check(!schedule.poll(now: 59, allowed: true), "Balloon waits")
        check(!schedule.poll(now: 60, allowed: false), "Hidden suppresses balloons")
        check(schedule.poll(now: 120, allowed: true), "Balloon appears when due")
        check(schedule.isVisible(now: 124) && !schedule.isVisible(now: 125), "Balloon expires")
        check(!schedule.poll(now: 125, allowed: true), "No duplicate balloon")
        check(QuietHours.contains(hour: 23, start: 22, end: 8), "Quiet hours span midnight")
        check(!QuietHours.contains(hour: 8, start: 22, end: 8), "Quiet hours end boundary")
        let valid = Data(#"{"id":"mochi","name":"Mochi","image":"mochi.png","columns":8,"rows":8,"fps":8,"actions":{"walk":0,"idle":1,"sleep":2,"eat":3,"groom":4,"play":5,"stretch":6}}"#.utf8)
        let pack = try SpritePack.decode(valid)
        check(pack.frame(action: .stretch, index: 7, width: 1280, height: 1280) == CGRect(x: 1120, y: 960, width: 160, height: 160), "Seven actions use correct atlas row")
        let bad = Data(#"{"id":"test","name":"Test","image":"../outside.png","columns":8,"rows":7,"fps":8,"actions":{"idle":0}}"#.utf8)
        do { _ = try SpritePack.decode(bad); print("FAIL: Traversal accepted"); exit(1) } catch { count += 1; print("PASS: Reject unsafe pack") }
        let settings = PetSettings(character: .blueby, mode: .stay, size: 1.4, opacity: 0.75)
        let restored = try JSONDecoder().decode(PetSettings.self, from: JSONEncoder().encode(settings))
        check(restored == settings, "Settings persist")
        print("\(count) checks passed")
    }
}
