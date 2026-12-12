import SwiftUI

struct CanvasCardFlipRevealModifier: ViewModifier {
    let degrees: Double

    private var yawRadians: Double {
        degrees * .pi / 180
    }

    /// Slight pitch while turning — avoids a flat carousel spin.
    private var pitchDegrees: Double {
        -sin(yawRadians) * 11
    }

    /// Tiny roll on the way down for a tossed-card feel.
    private var rollDegrees: Double {
        sin(yawRadians * 1.35) * 3.5
    }

    private var faceVisibility: CGFloat {
        CGFloat(0.76 + 0.24 * abs(cos(yawRadians)))
    }

    private var depthScale: CGFloat {
        let edge = abs(sin(yawRadians))
        return CGFloat(0.9 + 0.1 * (1 - edge * 0.55))
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(depthScale, anchor: .center)
            .opacity(Double(faceVisibility))
            .rotation3DEffect(
                .degrees(pitchDegrees),
                axis: (x: 1, y: 0, z: 0),
                anchor: .center,
                perspective: CanvasImageFlipPreferences.flipPerspective
            )
            .rotation3DEffect(
                .degrees(rollDegrees),
                axis: (x: 0, y: 0, z: 1),
                anchor: .center,
                perspective: CanvasImageFlipPreferences.flipPerspective
            )
            .rotation3DEffect(
                .degrees(degrees),
                axis: (x: 0, y: 1, z: 0),
                anchor: .center,
                perspective: CanvasImageFlipPreferences.flipPerspective
            )
    }
}

extension View {
    func canvasCardFlipReveal(degrees: Double) -> some View {
        modifier(CanvasCardFlipRevealModifier(degrees: degrees))
    }
}
