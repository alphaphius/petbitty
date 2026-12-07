import XCTest
@testable import PetbittyCore

final class MovementTests: XCTestCase {
    func testBottomWalkerReversesAtEndpoint() {
        var walker = EdgeWalker(progress: 0.9, direction: 1, travel: 1)
        walker.advance(distance: 0.2, mode: .walk)
        XCTAssertEqual(walker.progress, 0.9, accuracy: 0.0001)
        XCTAssertEqual(walker.direction, -1)
    }

    func testStayModeDoesNotMove() {
        var walker = EdgeWalker(progress: 0.4, direction: 1, travel: 1)
        walker.advance(distance: 0.8, mode: .stay)
        XCTAssertEqual(walker.progress, 0.4, accuracy: 0.0001)
    }
}
