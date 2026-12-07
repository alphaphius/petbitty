import Foundation
import CoreGraphics

public struct SpriteClip: Codable, Equatable, Sendable {
    public var row: Int
    public var frames: [Int]
    public var durations: [Double]
    public var loop: Bool

    public init(row: Int, frames: [Int], durations: [Double], loop: Bool) {
        self.row = row
        self.frames = frames
        self.durations = durations
        self.loop = loop
    }

    fileprivate func isValid(columns: Int, rows: Int) -> Bool {
        (0..<rows).contains(row) && (1...128).contains(frames.count)
            && frames.count == durations.count
            && frames.allSatisfy { (0..<columns).contains($0) }
            && durations.allSatisfy { $0.isFinite && (0.02...10).contains($0) }
    }
}

public struct SpritePack: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var image: String
    public var columns: Int
    public var rows: Int
    public var fps: Double
    public var actions: [String: Int]
    public var clips: [String: SpriteClip]? = nil
    public var transitions: [String: SpriteClip]? = nil
    public var transitionImage: String? = nil
    public var speedMultiplier: Double? = nil
    public var defaultFacingLeft: Bool? = nil
    public var preserveCellPosition: Bool? = nil
    public var fixedGrid: Bool? = nil
    public var walkCycleDistance: Double? = nil
    public var mirrorTurnAfterFrontPose: Bool? = nil

    public static func decode(_ data: Data) throws -> SpritePack {
        let pack = try JSONDecoder().decode(Self.self, from: data)
        guard !pack.id.isEmpty, pack.id.count <= 80,
              pack.id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              !pack.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              pack.name.count <= 80,
              safeImageFilename(pack.image),
              pack.transitionImage.map(safeImageFilename) ?? true,
              (1...32).contains(pack.columns), (1...32).contains(pack.rows),
              pack.fps.isFinite, (1...30).contains(pack.fps),
              pack.actions["idle"] != nil, pack.actions["walk"] != nil,
              pack.actions.values.allSatisfy({ (0..<pack.rows).contains($0) }),
              pack.speedMultiplier.map({ $0.isFinite && (0.1...2).contains($0) }) ?? true,
              pack.walkCycleDistance.map({ $0.isFinite && (0.1...2).contains($0) }) ?? true,
              pack.clips?.allSatisfy({ action, clip in
                  AnimationName(rawValue: action) != nil && clip.isValid(columns: pack.columns, rows: pack.rows)
              }) ?? true,
              pack.transitions?.allSatisfy({ key, clip in
                  let names = key.split(separator: ">", omittingEmptySubsequences: false)
                  return names.count == 2 && names.allSatisfy { AnimationName(rawValue: String($0)) != nil }
                      && clip.isValid(columns: pack.columns, rows: pack.rows)
              }) ?? true else {
            throw PackError.invalidManifest
        }
        return pack
    }

    private static func safeImageFilename(_ filename: String) -> Bool {
        !filename.isEmpty && !filename.contains("/") && !filename.contains("\\") && !filename.hasPrefix(".")
    }

    public func clip(for action: AnimationName) -> SpriteClip {
        if let configured = clips?[action.rawValue] { return configured }
        let rhythm: [Double]
        switch action {
        case .walk: rhythm = [0.125]
        case .idle: rhythm = [0.7, 0.2, 0.16, 0.2, 0.6, 0.2, 0.16, 0.2]
        case .sleep: rhythm = [0.32, 0.36, 0.4, 0.5, 0.38, 0.36, 0.4, 0.55]
        case .eat: rhythm = [0.18, 0.12, 0.16, 0.25, 0.18, 0.12, 0.16, 0.35]
        case .groom: rhythm = [0.22, 0.14, 0.16, 0.24, 0.18, 0.14, 0.16, 0.34]
        case .play: rhythm = [0.12, 0.1, 0.1, 0.16, 0.12, 0.1, 0.12, 0.28]
        case .stretch: rhythm = [0.16, 0.16, 0.2, 0.28, 0.24, 0.18, 0.16, 0.3]
        }
        let frames = Array(0..<columns)
        return SpriteClip(row: actions[action.rawValue] ?? actions["idle"] ?? 0,
                          frames: frames, durations: frames.map { rhythm[$0 % rhythm.count] * 8 / fps },
                          loop: action != .play && action != .stretch)
    }

    /// New atlases declare the fraction of a displayed sprite square traveled
    /// during one cycle. Older or imported packs retain their original cadence.
    public func walkPlaybackRate(distance: Double, elapsed: Double, displaySize: Double, finishingCycle: Bool) -> Double {
        guard elapsed > 0 else { return 0 }
        let speed = distance / elapsed
        let minimum = finishingCycle ? 0.8 : 0
        if let stride = walkCycleDistance {
            guard displaySize > 0 else { return minimum }
            let duration = clip(for: .walk).durations.reduce(0, +)
            return max(minimum, speed * duration / (stride * displaySize))
        }
        return max(finishingCycle ? 0.8 : 0.2, min(2.5, speed / max(1, 45 * (speedMultiplier ?? 1))))
    }

    public func turnFrame(at progress: Double) -> (index: Int, oppositeFacing: Bool)? {
        guard let clip = transition(from: .walk, to: .walk) else { return nil }
        let phase = progress * clip.durations.reduce(0, +)
        var endpoint = 0.0
        let position = clip.durations.firstIndex { duration in
            endpoint += duration
            return phase < endpoint
        } ?? clip.frames.count - 1
        return (clip.frames[position], mirrorTurnAfterFrontPose == true && position > clip.frames.count / 2)
    }

    public func transition(from: AnimationName, to: AnimationName) -> SpriteClip? {
        transitions?["\(from.rawValue)>\(to.rawValue)"]
    }

    public func frame(action: AnimationName, index: Int, width: Int, height: Int) -> CGRect {
        let column = ((index % columns) + columns) % columns
        let row = actions[action.rawValue] ?? actions["idle"] ?? 0
        let x0 = column * width / columns
        let x1 = (column + 1) * width / columns
        let y0 = row * height / rows
        let y1 = (row + 1) * height / rows
        return CGRect(x: CGFloat(x0), y: CGFloat(y0), width: CGFloat(x1 - x0), height: CGFloat(y1 - y0))
    }
}

public enum PackError: LocalizedError {
    case invalidManifest, invalidImage, duplicateID
    public var errorDescription: String? {
        switch self {
        case .invalidManifest: return "This character pack has an invalid manifest. Use a safe image filename, walk and idle actions, and valid frame rows."
        case .invalidImage: return "The character image could not be read, is too large, or does not match the atlas grid."
        case .duplicateID: return "A character with this ID already exists. Give the new pack a unique ID."
        }
    }
}
