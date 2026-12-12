import SwiftUI

struct CanvasImageCornerLifeOverlay: View {
    let frameWidth: CGFloat
    let frameHeight: CGFloat
    let cardID: String
    let phase: CGFloat
    let zoom: CGFloat
    let effectScale: CGFloat

    private let cornerRadius: CGFloat = 4
    private let basePulseHalf: CGFloat = 0.11
    private let pulseColor = Color(hexString: CanvasImageCardLifePreferences.pulseColorHex)
        ?? Color(red: 1, green: 220 / 255, blue: 226 / 255)
    private let pulseAccentColor = Color(red: 1, green: 158 / 255, blue: 176 / 255)

    private var travelPhase: CGFloat {
        (phase + CanvasImageCardLifePreferences.cardPhaseOffset(for: cardID))
            .truncatingRemainder(dividingBy: 1)
    }

    private var cornerPulse: Double {
        CanvasImageCardLifePreferences.pulseOpacity(
            phase: phase,
            cardOffset: CanvasImageCardLifePreferences.cardPhaseOffset(for: cardID)
        )
    }

    private var lineScale: CGFloat {
        1 / max(zoom, 0.12)
    }

    private var pulseHalf: CGFloat {
        basePulseHalf
            * effectScale
            * CanvasImageCardLifePreferences.pulseArcLengthScale
    }

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let borderPath = Path(roundedRect: rect, cornerRadius: cornerRadius)
            let glowWidth = strokeWidth(5.5)
            let bodyWidth = strokeWidth(3.2)
            let coreWidth = strokeWidth(1.8)

            drawTravelingPulse(
                context: &context,
                path: borderPath,
                centerPhase: travelPhase,
                pulseHalf: pulseHalf,
                glowWidth: glowWidth,
                bodyWidth: bodyWidth,
                coreWidth: coreWidth
            )
        }
        .overlay {
            cornerAccents
        }
        .frame(width: frameWidth, height: frameHeight)
        .allowsHitTesting(false)
    }

    private func strokeWidth(_ base: CGFloat) -> CGFloat {
        max(base * lineScale * effectScale, 2.0 * lineScale)
    }

    private var cornerAccents: some View {
        let dot = max(7 * lineScale * effectScale, 4.0 * lineScale)
        return ZStack {
            ForEach(Array(cornerPoints.enumerated()), id: \.offset) { _, corner in
                RoundedRectangle(cornerRadius: max(1.5 * effectScale, 1.2), style: .continuous)
                    .fill(pulseColor.opacity(cornerPulse * 0.95))
                    .frame(width: dot, height: dot)
                    .overlay(
                        RoundedRectangle(cornerRadius: max(1.5 * effectScale, 1.2), style: .continuous)
                            .stroke(
                                pulseAccentColor.opacity(min(cornerPulse * 0.7, 1)),
                                lineWidth: max(1.0 * effectScale, 0.9)
                            )
                    )
                    .position(corner)
            }
        }
    }

    private var cornerPoints: [CGPoint] {
        [
            CGPoint(x: 0, y: 0),
            CGPoint(x: frameWidth, y: 0),
            CGPoint(x: frameWidth, y: frameHeight),
            CGPoint(x: 0, y: frameHeight),
        ]
    }

    private func drawTravelingPulse(
        context: inout GraphicsContext,
        path: Path,
        centerPhase: CGFloat,
        pulseHalf: CGFloat,
        glowWidth: CGFloat,
        bodyWidth: CGFloat,
        coreWidth: CGFloat
    ) {
        let pulseStart = centerPhase - pulseHalf
        let pulseEnd = centerPhase + pulseHalf
        let glow = GraphicsContext.Shading.color(pulseColor.opacity(0.65))
        let body = GraphicsContext.Shading.color(pulseColor.opacity(0.98))
        let core = GraphicsContext.Shading.color(pulseAccentColor.opacity(0.92))

        func strokeSlice(from start: CGFloat, to end: CGFloat) {
            guard end > start + 0.002 else { return }
            let slice = path.trimmedPath(from: start, to: end)
            context.stroke(
                slice,
                with: glow,
                style: StrokeStyle(lineWidth: glowWidth, lineCap: .round, lineJoin: .round)
            )
            context.stroke(
                slice,
                with: body,
                style: StrokeStyle(lineWidth: bodyWidth, lineCap: .round, lineJoin: .round)
            )
            context.stroke(
                slice,
                with: core,
                style: StrokeStyle(lineWidth: coreWidth, lineCap: .round, lineJoin: .round)
            )
        }

        if pulseStart < 0 {
            strokeSlice(from: pulseStart + 1, to: 1)
            strokeSlice(from: 0, to: pulseEnd)
        } else if pulseEnd > 1 {
            strokeSlice(from: pulseStart, to: 1)
            strokeSlice(from: 0, to: pulseEnd - 1)
        } else {
            strokeSlice(from: pulseStart, to: pulseEnd)
        }
    }
}
