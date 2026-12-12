import Foundation
import SwiftUI

enum CanvasImageFlipPreferences {
    static let timelapseFlipCountKey = "canvasTimelapseImageFlipCount"
    static let characterBuildFlipCountKey = "canvasCharacterBuildImageFlipCount"

    static let defaultTimelapseFlipCount = 1
    static let defaultCharacterBuildFlipCount = 2

    static let minFlipCount = 0
    static let maxTimelapseFlipCount = 3
    static let maxCharacterBuildFlipCount = 4

    static let secondsPerFlip: TimeInterval = 0.85
    static let flipPerspective: CGFloat = 0.38
    static let flipCompletionBufferMs: Int = 120

    struct FlipSegment {
        let start: Double
        /// +1 or -1 applied to a 180° Y turn from `start`.
        let direction: Double
    }

    /// Alternating half-turns that always finish face-forward at 0°.
    static func flipSegments(flipCount: Int) -> [FlipSegment] {
        let count = max(0, flipCount)
        guard count > 0 else { return [] }

        var segments: [FlipSegment] = []
        var current = count.isMultiple(of: 2) ? 0.0 : 180.0
        for _ in 0..<count {
            let direction = current == 0 ? 1.0 : -1.0
            segments.append(FlipSegment(start: current, direction: direction))
            current += direction * 180
        }
        return segments
    }

    static func flipDuration(flipCount: Int) -> TimeInterval {
        let count = max(0, flipCount)
        guard count > 0 else { return 0 }
        return secondsPerFlip * Double(count)
    }

    static func flipAnimation(duration: TimeInterval) -> Animation {
        .timingCurve(0.32, 1.06, 0.45, 1.0, duration: max(duration, 0.01))
    }

    static func flipCompletionWaitMs(flipCount: Int, reduceMotion: Bool) -> Int {
        guard !reduceMotion else { return 0 }
        let duration = flipDuration(flipCount: flipCount)
        guard duration > 0 else { return 0 }
        return Int(duration * 1000) + flipCompletionBufferMs
    }

    static func clampedTimelapseFlipCount(_ value: Int) -> Int {
        min(max(value, minFlipCount), maxTimelapseFlipCount)
    }

    static func clampedCharacterBuildFlipCount(_ value: Int) -> Int {
        min(max(value, minFlipCount), maxCharacterBuildFlipCount)
    }
}
