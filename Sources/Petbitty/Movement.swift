import Foundation

public struct EdgeWalker: Equatable, Sendable {
    public private(set) var progress: Double
    public private(set) var direction: Double
    public let travel: Double

    public init(progress: Double = 0, direction: Double = 1, travel: Double = 1) {
        self.progress = min(max(progress, 0), 1)
        self.direction = direction < 0 ? -1 : 1
        self.travel = max(travel, 0.0001)
    }

    public mutating func advance(distance: Double, mode: PetMode) {
        guard mode == .walk else { return }
        var next = progress + (max(distance, 0) / travel) * direction
        while next < 0 || next > 1 {
            if next > 1 { next = 2 - next; direction = -1 }
            if next < 0 { next = -next; direction = 1 }
        }
        progress = next
    }
}
