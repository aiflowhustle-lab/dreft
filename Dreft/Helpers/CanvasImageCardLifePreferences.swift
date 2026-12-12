import Foundation

enum CanvasImageCardLifePreferences {
    static let enabledKey = "canvasImageCardCornerLifeEnabled"
    static let speedKey = "canvasImageCardBorderLifeSpeed"
    static let sizeKey = "canvasImageCardBorderLifeSize"

    static let defaultEnabled = true
    static let defaultSpeed = 1.0
    static let defaultSize = 1.0
    static let minSpeed = 0.25
    static let maxSpeed = 3.0
    static let minSize = 0.35
    static let maxSize = 1.5

    /// How much of the border the traveling pulse covers at 100% size (10% = short tick).
    static let pulseArcLengthScale: CGFloat = 0.1

    /// One full border loop at normal speed (1.0×).
    static let baseLoopDuration: TimeInterval = 2.8

    static let pulseColorHex = "#FFDCE2"

    static func clampedSpeed(_ value: Double) -> Double {
        min(max(value, minSpeed), maxSpeed)
    }

    static func clampedSize(_ value: Double) -> Double {
        min(max(value, minSize), maxSize)
    }

    static func loopDuration(speed: Double) -> TimeInterval {
        baseLoopDuration / clampedSpeed(speed)
    }

    static func phase(at date: Date, speed: Double) -> CGFloat {
        let duration = loopDuration(speed: speed)
        let elapsed = date.timeIntervalSinceReferenceDate / duration
        return CGFloat(elapsed - floor(elapsed))
    }

    static func cardPhaseOffset(for cardID: String) -> CGFloat {
        var hash: UInt64 = 5381
        for byte in cardID.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return CGFloat(hash % 997) / 997
    }

    static func pulseOpacity(phase: CGFloat, cardOffset: CGFloat) -> Double {
        let t = (phase + cardOffset).truncatingRemainder(dividingBy: 1)
        return 0.28 + 0.52 * (0.5 + 0.5 * sin(t * 2 * .pi))
    }
}
