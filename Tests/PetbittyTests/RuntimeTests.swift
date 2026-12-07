import XCTest
@testable import PetbittyCore

final class RuntimeTests: XCTestCase {
    func testHiddenPetReturnsToStayAfterDeadline() {
        var runtime = PetRuntime(mode: .stay)
        runtime.hide(for: 600, now: 100)
        runtime.tick(now: 699)
        XCTAssertEqual(runtime.mode, .hidden)
        runtime.tick(now: 700)
        XCTAssertEqual(runtime.mode, .stay)
        XCTAssertNil(runtime.hiddenUntil)
    }

    func testChangingModeCancelsHideTimer() {
        var runtime = PetRuntime(mode: .walk)
        runtime.hide(for: 30, now: 100)
        runtime.setMode(.stay)
        runtime.tick(now: 150)
        XCTAssertEqual(runtime.mode, .stay)
        XCTAssertNil(runtime.hiddenUntil)
    }

    func testBalloonWaitsForIntervalExpiresAndDoesNotQueueWhileHidden() {
        var schedule = BalloonSchedule(interval: 60, duration: 5, now: 0)
        XCTAssertFalse(schedule.poll(now: 59, allowed: true))
        XCTAssertFalse(schedule.poll(now: 60, allowed: false))
        XCTAssertTrue(schedule.poll(now: 120, allowed: true))
        XCTAssertTrue(schedule.isVisible(now: 124))
        XCTAssertFalse(schedule.isVisible(now: 125))
        XCTAssertFalse(schedule.poll(now: 125, allowed: true))
    }

    func testPackRejectsTraversalAndMissingAnimations() throws {
        let data = Data(#"{"id":"custom","name":"Test","image":"../outside.png","columns":8,"rows":7,"fps":8}"#.utf8)
        XCTAssertThrowsError(try SpritePack.decode(data))
    }

    func testPackComputesFrameRectsWithExplicitRowCount() throws {
        let data = Data(#"{"id":"mochi","name":"Mochi","image":"mochi.png","columns":8,"rows":8,"fps":8,"actions":{"walk":0,"idle":1,"sleep":2,"eat":3,"groom":4,"play":5,"stretch":6}}"#.utf8)
        let pack = try SpritePack.decode(data)
        let frame = pack.frame(action: .stretch, index: 7, width: 1280, height: 1280)
        XCTAssertEqual(frame, CGRect(x: 1120, y: 960, width: 160, height: 160))
    }

    func testQuietHoursAcrossMidnightAndNormalRange() {
        XCTAssertTrue(QuietHours.contains(hour: 23, start: 22, end: 8))
        XCTAssertTrue(QuietHours.contains(hour: 7, start: 22, end: 8))
        XCTAssertFalse(QuietHours.contains(hour: 8, start: 22, end: 8))
        XCTAssertTrue(QuietHours.contains(hour: 13, start: 12, end: 14))
        XCTAssertFalse(QuietHours.contains(hour: 15, start: 12, end: 14))
    }
}
