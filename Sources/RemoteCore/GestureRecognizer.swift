import Foundation

public enum ControlMode: String, Codable, CaseIterable, Equatable {
    case remote
    case trackpad

    public var displayName: String {
        switch self {
        case .remote: return "遙控器模式 (Remote)"
        case .trackpad: return "觸控板模式 (Trackpad)"
        }
    }

    public func toggled() -> ControlMode {
        self == .remote ? .trackpad : .remote
    }
}

public enum SwipeDirection: String, Codable, CaseIterable, Equatable {
    case up
    case down
    case left
    case right

    public var asRemoteButton: RemoteButton {
        switch self {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        }
    }
}

public enum TouchState: Int, Equatable {
    case began
    case moved
    case ended
    case cancelled

    /// Maps MultitouchSupport raw contact state integers to TouchState.
    public static func fromMultitouchState(_ raw: Int32, fingerCount: Int32) -> TouchState {
        if fingerCount <= 0 {
            return .ended
        }
        switch raw {
        case 1, 2, 3: return .began
        case 4: return .moved
        case 5, 6, 7: return .ended
        default: return .cancelled
        }
    }
}

public struct TouchFrame: Equatable {
    public let x: Double
    public let y: Double
    public let normalized: Bool
    public let state: TouchState
    public let timestamp: TimeInterval
    public let fingerCount: Int

    public init(
        x: Double,
        y: Double,
        normalized: Bool = true,
        state: TouchState,
        timestamp: TimeInterval,
        fingerCount: Int = 1
    ) {
        self.x = x
        self.y = y
        self.normalized = normalized
        self.state = state
        self.timestamp = timestamp
        self.fingerCount = fingerCount
    }
}

public enum GestureOutput: Equatable {
    case cursorMove(dx: Double, dy: Double)
    case scroll(dx: Double, dy: Double)
    case swipe(SwipeDirection)
}

public struct GestureSettings: Codable, Equatable {
    public var trackpadSensitivity: Double
    public var precisionThreshold: Double
    public var precisionMultiplier: Double
    public var accelerationMultiplier: Double
    public var swipeDeadzone: Double
    public var swipeCooldown: TimeInterval
    public var rightEdgeScrollThreshold: Double
    public var scrollSensitivity: Double
    public var invertY: Bool

    public init(
        trackpadSensitivity: Double = 620.0,
        precisionThreshold: Double = 0.008,
        precisionMultiplier: Double = 0.45,
        accelerationMultiplier: Double = 1.65,
        swipeDeadzone: Double = 0.18,
        swipeCooldown: TimeInterval = 0.18,
        rightEdgeScrollThreshold: Double = 0.80,
        scrollSensitivity: Double = 260.0,
        invertY: Bool = true
    ) {
        self.trackpadSensitivity = trackpadSensitivity
        self.precisionThreshold = precisionThreshold
        self.precisionMultiplier = precisionMultiplier
        self.accelerationMultiplier = accelerationMultiplier
        self.swipeDeadzone = swipeDeadzone
        self.swipeCooldown = swipeCooldown
        self.rightEdgeScrollThreshold = rightEdgeScrollThreshold
        self.scrollSensitivity = scrollSensitivity
        self.invertY = invertY
    }
}

/// Converts raw touch frames from the Siri Remote touch surface (1st/2nd/3rd/4th gen) into
/// trackpad cursor movement and right-edge scroll. Unified since 2026-12-25: there is no
/// separate Remote swipe mode any more.
public final class GestureRecognizer {
    /// Kept for source compatibility; the touch surface always behaves as a trackpad.
    public var mode: ControlMode
    public var settings: GestureSettings

    private var isTouching: Bool = false
    private var lastX: Double = 0
    private var lastY: Double = 0
    private var anchorX: Double = 0
    private var anchorY: Double = 0
    private var lastSwipeTime: TimeInterval = -10.0
    private var inEdgeScrollZone: Bool = false
    /// Remote mode: one swipe per touch. Previously the anchor moved to the current
    /// point after each swipe, so one continuous thumb swipe fired again every
    /// swipeCooldown (0.18 s), which made changing swipeDeadzone feel ineffective.
    private var swipeFiredForTouch: Bool = false

    // Accumulators for relative HID axis fallback
    private var relAccumX: Double = 0
    private var relAccumY: Double = 0

    public init(mode: ControlMode = .trackpad, settings: GestureSettings = GestureSettings()) {
        self.mode = mode
        self.settings = settings
    }

    public func reset() {
        isTouching = false
        swipeFiredForTouch = false
        inEdgeScrollZone = false
        relAccumX = 0
        relAccumY = 0
    }

    public func process(frame: TouchFrame) -> [GestureOutput] {
        switch frame.state {
        case .ended, .cancelled:
            isTouching = false
            swipeFiredForTouch = false
            inEdgeScrollZone = false
            return []

        case .began:
            isTouching = true
            swipeFiredForTouch = false
            lastX = frame.x
            lastY = frame.y
            anchorX = frame.x
            anchorY = frame.y
            inEdgeScrollZone = frame.normalized && (frame.x >= settings.rightEdgeScrollThreshold)
            return []

        case .moved:
            if !isTouching {
                isTouching = true
                swipeFiredForTouch = false
                lastX = frame.x
                lastY = frame.y
                anchorX = frame.x
                anchorY = frame.y
                inEdgeScrollZone = frame.normalized && (frame.x >= settings.rightEdgeScrollThreshold)
                return []
            }

            let rawDX = frame.x - lastX
            let rawDY = frame.y - lastY
            lastX = frame.x
            lastY = frame.y

            // Unified behavior: the touch surface is always a trackpad (no Remote swipe mode).
            return processTrackpadDelta(rawDX: rawDX, rawDY: rawDY, normalized: frame.normalized)
        }
    }

    /// Fallback path when macOS delivers relative HID X/Y axis deltas instead of MultitouchSupport frames.
    /// Fallback path when macOS delivers relative HID X/Y axis deltas instead of MultitouchSupport frames.
    /// Unified behavior: always moves the cursor like the trackpad path.
    public func processRelativeHIDAxis(dx: Double, dy: Double, timestamp: TimeInterval) -> [GestureOutput] {
        if dx == 0 && dy == 0 { return [] }
        let normDX = dx / 120.0
        let normDY = dy / 120.0
        return processTrackpadDelta(rawDX: normDX, rawDY: normDY, normalized: true)
    }

    private func processTrackpadDelta(rawDX: Double, rawDY: Double, normalized: Bool) -> [GestureOutput] {
        let dySign = settings.invertY ? -1.0 : 1.0
        let dx = rawDX
        let dy = rawDY * dySign

        if inEdgeScrollZone {
            let scrollY = dy * settings.scrollSensitivity
            if abs(scrollY) < 0.01 { return [] }
            return [.scroll(dx: 0, dy: scrollY)]
        }

        let mag = hypot(dx, dy)
        if mag < 1e-6 { return [] }

        let baseScale = normalized ? settings.trackpadSensitivity : 1.0
        let gain: Double
        if mag < settings.precisionThreshold {
            gain = settings.precisionMultiplier
        } else if mag > settings.precisionThreshold * 4.0 {
            gain = settings.accelerationMultiplier
        } else {
            let t = (mag - settings.precisionThreshold) / (settings.precisionThreshold * 3.0)
            gain = settings.precisionMultiplier + t * (settings.accelerationMultiplier - settings.precisionMultiplier)
        }

        return [.cursorMove(dx: dx * baseScale * gain, dy: dy * baseScale * gain)]
    }
}
