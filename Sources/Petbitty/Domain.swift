import Foundation

public enum CharacterID: String, Codable, CaseIterable, Sendable {
    case somjeed, mochi, blueby, tinyDragon, pebble
}

public enum AnimationName: String, Codable, CaseIterable, Sendable {
    case walk, idle, sleep, eat, groom, play, stretch
}

public enum Edge: String, Codable, CaseIterable, Sendable {
    case bottom, left, right, top
}

public enum PetMode: String, Codable, Sendable {
    case walk, stay, hidden, paused
}

public struct CharacterManifest: Codable, Equatable, Sendable {
    public let id: CharacterID
    public let displayName: String
    public let animations: [AnimationName]
    public let frameRate: Double

    public init(id: CharacterID, displayName: String, animations: [AnimationName] = AnimationName.allCases, frameRate: Double = 8) {
        self.id = id
        self.displayName = displayName
        self.animations = animations
        self.frameRate = frameRate
    }

    public static let initialModels: [CharacterManifest] = [
        .init(id: .somjeed, displayName: "Somjeed"),
        .init(id: .mochi, displayName: "Mochi"),
        .init(id: .blueby, displayName: "Blueby"),
        .init(id: .tinyDragon, displayName: "Tiny Dragon"),
        .init(id: .pebble, displayName: "Pebble")
    ]
}

public struct PetSettings: Codable, Equatable, Sendable {
    public var character: CharacterID
    public var edge: Edge
    public var mode: PetMode
    public var size: Double
    public var opacity: Double
    public var speed: Double

    public init(character: CharacterID = .somjeed, edge: Edge = .bottom, mode: PetMode = .walk, size: Double = 1, opacity: Double = 1, speed: Double = 1) {
        self.character = character
        self.edge = edge
        self.mode = mode
        self.size = size
        self.opacity = opacity
        self.speed = speed
    }
}
