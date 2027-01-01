import Foundation

/// Decides when the remote's multitouch stream should be stopped to save battery, and when it
/// may be restarted. Pure state machine (no timers, no MultitouchSupport) so it is unit-testable.
///
/// - After `idleTimeout` seconds without touch (finger on surface) or button activity, the stream
///   should stop.
/// - While stopped for idle, only a physical button *press* restarts it; the periodic touch
///   health check must not restart it.
public struct TouchIdlePolicy: Equatable {
    public static let defaultIdleTimeout: TimeInterval = 180

    public let idleTimeout: TimeInterval
    public private(set) var lastActivity: TimeInterval
    public private(set) var isStoppedForIdle: Bool = false
    /// True while a finger is on the touch surface; never stop mid-touch (e.g. press-and-drag).
    public private(set) var isTouching: Bool = false

    public init(idleTimeout: TimeInterval = TouchIdlePolicy.defaultIdleTimeout, now: TimeInterval) {
        self.idleTimeout = idleTimeout
        self.lastActivity = now
    }

    /// Any button edge (press or release) counts as activity.
    public mutating func noteButtonActivity(at now: TimeInterval) {
        lastActivity = max(lastActivity, now)
    }

    /// Touch frame from the remote. Frames without fingers (lift / hover end) are not activity.
    public mutating func noteTouchFrame(fingerCount: Int, at now: TimeInterval) {
        if fingerCount > 0 {
            isTouching = true
            lastActivity = max(lastActivity, now)
        } else if isTouching {
            isTouching = false
            lastActivity = max(lastActivity, now)
        }
    }

    /// Remote connected or reconnected: start counting again with the stream running.
    public mutating func reset(at now: TimeInterval) {
        lastActivity = now
        isStoppedForIdle = false
        isTouching = false
    }

    public func idleSeconds(at now: TimeInterval) -> TimeInterval {
        max(0, now - lastActivity)
    }

    /// Call periodically. Returns true exactly once when the stream should be stopped for idle.
    public mutating func shouldStop(at now: TimeInterval, streamActive: Bool) -> Bool {
        guard streamActive, !isStoppedForIdle, !isTouching else { return false }
        guard idleSeconds(at: now) >= idleTimeout else { return false }
        isStoppedForIdle = true
        isTouching = false
        return true
    }

    /// Call on a physical button press. Returns true if the stream should be restarted.
    public mutating func buttonPressed(at now: TimeInterval) -> Bool {
        lastActivity = max(lastActivity, now)
        guard isStoppedForIdle else { return false }
        isStoppedForIdle = false
        return true
    }

    /// The 3-second health check may re-attach the touch surface only when it was not stopped for idle.
    public var allowsHealthReattach: Bool {
        !isStoppedForIdle
    }
}
