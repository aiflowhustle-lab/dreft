import SwiftUI

struct TimelapseWandButton: View {
    let isPlaying: Bool
    let isDisabled: Bool
    let isDragging: Bool
    let onToggle: () -> Void
    var tooltipAnchor: ObsidianTooltipAnchor = .center

    @State private var isHovered = false

    private var tooltipText: String {
        isPlaying ? "Stop timelapse animation" : "Start timelapse animation"
    }

    #if os(iOS)
    private let iconSize: CGFloat = 17
    private let controlSize: CGFloat = 44
    private let cornerRadius: CGFloat = 8
    #else
    private let iconSize: CGFloat = 15
    private let controlSize: CGFloat = 36
    private let cornerRadius: CGFloat = 7
    #endif

    var body: some View {
        Image(systemName: "wand.and.stars")
            .font(.system(size: iconSize, weight: .medium))
            .foregroundStyle(Color(red: 0.38, green: 0.38, blue: 0.38))
            .frame(width: controlSize, height: controlSize)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(red: 0.96, green: 0.96, blue: 0.96))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(Color.black.opacity(isDragging ? 0.14 : 0.08), lineWidth: 1)
                    )
            )
            .scaleEffect(isDragging ? 1.06 : 1)
            .shadow(
                color: Color.black.opacity(isDragging ? 0.22 : 0.08),
                radius: isDragging ? 14 : 4,
                y: isDragging ? 8 : 2
            )
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isDragging)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onTapGesture {
                guard !isDisabled, !isDragging else { return }
                onToggle()
            }
            #if os(macOS)
            .onHover { hovering in
                DispatchQueue.main.async {
                    isHovered = hovering && !isDragging
                }
            }
            #endif
            .background {
                Color.clear
                    .frame(width: controlSize, height: controlSize)
                    .obsidianTooltipBelow(
                        tooltipText,
                        isVisible: isHovered && !isDragging,
                        gap: controlSize + 4,
                        anchor: tooltipAnchor
                    )
            }
            .accessibilityLabel(tooltipText)
            .accessibilityAddTraits(isDragging ? .isSelected : [])
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

enum CanvasTimelapseChromeLayout {
    static let centerXKey = "canvasTimelapseCenterX"
    static let centerYKey = "canvasTimelapseCenterY"
    static let unset = -1.0
    static let chromePadding: CGFloat = 14
    static let dragActivationDistance: CGFloat = 5
    static let tapMovementThreshold: CGFloat = 8

    #if os(iOS)
    static let controlSize: CGFloat = 44
    #else
    static let controlSize: CGFloat = 36
    #endif

    static var chromeDiameter: CGFloat { controlSize + chromePadding * 2 }

    static func defaultCenter(in canvasSize: CGSize) -> CGPoint {
        let radius = chromeDiameter / 2
        return CGPoint(x: radius, y: radius)
    }

    static func resolvedCenter(in canvasSize: CGSize) -> CGPoint {
        let storedX = UserDefaults.standard.double(forKey: centerXKey)
        let storedY = UserDefaults.standard.double(forKey: centerYKey)
        guard storedX >= 0, storedY >= 0, canvasSize.width > 1, canvasSize.height > 1 else {
            return defaultCenter(in: canvasSize)
        }
        return clamp(
            CGPoint(x: storedX * canvasSize.width, y: storedY * canvasSize.height),
            in: canvasSize
        )
    }

    static func persist(center: CGPoint, in canvasSize: CGSize) {
        guard canvasSize.width > 1, canvasSize.height > 1 else { return }
        let clamped = clamp(center, in: canvasSize)
        UserDefaults.standard.set(Double(clamped.x / canvasSize.width), forKey: centerXKey)
        UserDefaults.standard.set(Double(clamped.y / canvasSize.height), forKey: centerYKey)
    }

    static func hitRect(in canvasSize: CGSize, center: CGPoint? = nil, expansion: CGFloat = 8) -> CGRect {
        let resolved = center ?? resolvedCenter(in: canvasSize)
        let size = chromeDiameter
        return CGRect(
            x: resolved.x - size / 2,
            y: resolved.y - size / 2,
            width: size,
            height: size
        ).insetBy(dx: -expansion, dy: -expansion)
    }

    static func clamp(_ center: CGPoint, in canvasSize: CGSize) -> CGPoint {
        let radius = chromeDiameter / 2
        let minX = radius
        let maxX = max(radius, canvasSize.width - radius)
        let minY = radius
        let maxY = max(radius, canvasSize.height - radius)
        return CGPoint(
            x: min(max(center.x, minX), maxX),
            y: min(max(center.y, minY), maxY)
        )
    }
}

/// Draggable timelapse wand — follows the pointer live while dragging; position persists per canvas tab.
struct CanvasTimelapseFloatingControl: View {
    let canvasSize: CGSize
    let isPlaying: Bool
    let isDisabled: Bool
    let onToggle: () -> Void

    @AppStorage(CanvasTimelapseChromeLayout.centerXKey) private var storedCenterX: Double = CanvasTimelapseChromeLayout.unset
    @AppStorage(CanvasTimelapseChromeLayout.centerYKey) private var storedCenterY: Double = CanvasTimelapseChromeLayout.unset
    @GestureState private var liveDragOffset: CGSize = .zero
    @State private var isDragging = false

    private var restingCenter: CGPoint {
        guard storedCenterX >= 0, storedCenterY >= 0, canvasSize.width > 1, canvasSize.height > 1 else {
            return CanvasTimelapseChromeLayout.defaultCenter(in: canvasSize)
        }
        return CanvasTimelapseChromeLayout.clamp(
            CGPoint(x: storedCenterX * canvasSize.width, y: storedCenterY * canvasSize.height),
            in: canvasSize
        )
    }

    private var displayCenter: CGPoint {
        CanvasTimelapseChromeLayout.clamp(
            CGPoint(
                x: restingCenter.x + liveDragOffset.width,
                y: restingCenter.y + liveDragOffset.height
            ),
            in: canvasSize
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: canvasSize.width, height: canvasSize.height)
                .allowsHitTesting(false)

            TimelapseWandButton(
                isPlaying: isPlaying,
                isDisabled: isDisabled,
                isDragging: isDragging,
                onToggle: onToggle,
                tooltipAnchor: .leading(caretCenterX: CanvasTimelapseChromeLayout.controlSize / 2)
            )
            .padding(CanvasTimelapseChromeLayout.chromePadding)
            .frame(
                width: CanvasTimelapseChromeLayout.chromeDiameter,
                height: CanvasTimelapseChromeLayout.chromeDiameter
            )
            .contentShape(Circle())
            .offset(x: displayOrigin.x, y: displayOrigin.y)
            .gesture(liveDragGesture)
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        .accessibilityHint("Drag to reposition the timelapse control")
    }

    private var displayOrigin: CGPoint {
        CGPoint(
            x: displayCenter.x - CanvasTimelapseChromeLayout.chromeDiameter / 2,
            y: displayCenter.y - CanvasTimelapseChromeLayout.chromeDiameter / 2
        )
    }

    private var liveDragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("canvasScreen"))
            .updating($liveDragOffset) { value, state, _ in
                state = value.translation
            }
            .onChanged { value in
                let moved = hypot(value.translation.width, value.translation.height)
                let dragging = moved >= CanvasTimelapseChromeLayout.dragActivationDistance
                if dragging != isDragging {
                    isDragging = dragging
                    #if os(iOS)
                    if dragging {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    #endif
                }
            }
            .onEnded { value in
                defer { isDragging = false }

                let moved = hypot(value.translation.width, value.translation.height)
                if moved < CanvasTimelapseChromeLayout.tapMovementThreshold {
                    onToggle()
                    return
                }

                let finalCenter = CanvasTimelapseChromeLayout.clamp(
                    CGPoint(
                        x: restingCenter.x + value.translation.width,
                        y: restingCenter.y + value.translation.height
                    ),
                    in: canvasSize
                )
                storedCenterX = Double(finalCenter.x / canvasSize.width)
                storedCenterY = Double(finalCenter.y / canvasSize.height)
            }
    }
}
