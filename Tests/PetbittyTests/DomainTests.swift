import XCTest
@testable import PetbittyCore

final class DomainTests: XCTestCase {
    func testInitialModelsContainFiveStableIDs() {
        XCTAssertEqual(CharacterManifest.initialModels.map(\.id), [.somjeed, .mochi, .blueby, .tinyDragon, .pebble])
    }

    func testSettingsRoundTrip() throws {
        let settings = PetSettings(character: .blueby, edge: .right, mode: .stay, size: 1.4, opacity: 0.75, speed: 0.8)
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(PetSettings.self, from: data), settings)
    }
}
