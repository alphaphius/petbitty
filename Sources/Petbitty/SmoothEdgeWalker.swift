import Foundation

/// A bounded bottom-edge path. Velocity is signed pixels per second; direction is ±1.
public struct SmoothEdgeWalker {
    public private(set) var progress: Double
    public private(set) var direction: Double
    public private(set) var velocity: Double = 0
    public var turnProgress: Double? { turnElapsed.map { min(1, $0 / activeTurnDuration) } }
    public var speedFraction: Double {
        selectedSpeed > 0 ? min(1, max(0, abs(velocity) / selectedSpeed)) : 0
    }

    private var activeTurnDuration = 0.35
    private var turnElapsed: Double?
    private var turnOrigin: Double = 1
    private var selectedSpeed: Double = 0

    public init(progress: Double = 0.25, direction: Double = 1) {
        self.progress = progress.isFinite ? min(1, max(0, progress)) : 0.25
        self.direction = direction.isFinite && direction < 0 ? -1 : 1
    }

    /// A configured turn duration is captured on arrival and remains fixed until that turn finishes.
    public mutating func advance(elapsed: Double, targetSpeed: Double, travel: Double, walking: Bool, turnDuration: Double = 0.35) {
        guard elapsed.isFinite, elapsed > 0 else { return }
        let requestedTurnDuration = turnDuration.isFinite && turnDuration > 0 ? min(1280, max(0.02, turnDuration)) : 0.35
        selectedSpeed = targetSpeed.isFinite ? min(2000, max(0, targetSpeed)) : 0
        guard travel.isFinite, travel > 0 else {
            velocity = 0
            return
        }
        // A suspended display should resume near its last visible location, without replaying
        // minutes of travel or producing a burst of boundary turns in a single update.
        let duration = min(elapsed, 1)
        let steps = max(1, Int(ceil(duration * 120)))
        let dt = duration / Double(steps)
        for _ in 0..<steps {
            if let turning = turnElapsed {
                let next = min(activeTurnDuration, turning + dt)
                velocity = 0
                direction = next >= activeTurnDuration / 2 - 0.000000000001 ? -turnOrigin : turnOrigin
                turnElapsed = next >= activeTurnDuration - 0.000000000001 ? nil : next
                continue
            }

            let moving = walking && selectedSpeed > 0
            let distance = (direction > 0 ? 1 - progress : progress) * travel
            if moving && distance <= 0.05 {
                beginTurn(duration: requestedTurnDuration)
                continue
            }
            let desired: Double
            if moving {
                let brakeDistance = max(2, selectedSpeed * 0.20)
                let approach = min(1, sqrt(max(0, distance / brakeDistance)))
                desired = direction * selectedSpeed * approach
            } else {
                desired = 0
            }
            let oldVelocity = velocity
            let response = moving ? 0.16 : 0.10
            velocity += (desired - velocity) * (1 - exp(-dt / response))
            if !moving && abs(velocity) < 0.01 { velocity = 0 }
            let displacement = (oldVelocity + velocity) * 0.5 * dt / travel
            progress = min(1, max(0, progress + displacement))
            if moving && ((direction > 0 && progress >= 1) || (direction < 0 && progress <= 0)) {
                beginTurn(duration: requestedTurnDuration)
            }
        }
    }

    private mutating func beginTurn(duration: Double) {
        progress = direction > 0 ? 1 : 0
        velocity = 0
        turnOrigin = direction
        activeTurnDuration = duration
        turnElapsed = 0
    }
}
