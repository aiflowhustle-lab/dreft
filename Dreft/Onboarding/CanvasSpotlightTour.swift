import SwiftUI

// MARK: - Anchors

enum CanvasTourAnchorID: String, Hashable, CaseIterable {
    case canvasTabs
    case documentHeader
    case sidebar
    case canvasSurface
    case bottomToolbar
    case selectedCard
    case zoomCluster
    case timelapseWand
    case historyCluster
    case canvasStatusBar
    case documentMenu
}

struct CanvasTourAnchorKey: PreferenceKey {
    static var defaultValue: [CanvasTourAnchorID: Anchor<CGRect>] = [:]

    static func reduce(
        value: inout [CanvasTourAnchorID: Anchor<CGRect>],
        nextValue: () -> [CanvasTourAnchorID: Anchor<CGRect>]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func canvasTourAnchor(_ id: CanvasTourAnchorID) -> some View {
        anchorPreference(key: CanvasTourAnchorKey.self, value: .bounds) { anchor in
            [id: anchor]
        }
    }
}

// MARK: - Steps

struct CanvasTourStep: Identifiable {
    let id: CanvasTourAnchorID
    let title: String
    let body: String
}

enum CanvasTourCopy {
    static let steps: [CanvasTourStep] = [
        CanvasTourStep(
            id: .canvasTabs,
            title: "Tabs for every open file",
            body: "Each note or canvas opens in its own tab. Switch between them here, or drag a tab to split the workspace side by side."
        ),
        CanvasTourStep(
            id: .documentHeader,
            title: "Your open canvas",
            body: "The header shows the canvas name. Use Back and Forward to move through recently opened files."
        ),
        CanvasTourStep(
            id: .sidebar,
            title: "Vault sidebar",
            body: "Browse your vault, search files, open the graph view, and jump to notes or canvases."
        ),
        CanvasTourStep(
            id: .canvasSurface,
            title: "The infinite canvas",
            body: "Pan by dragging empty space on Mac, or with two fingers on iPad. Pinch or use the zoom controls to get closer."
        ),
        CanvasTourStep(
            id: .bottomToolbar,
            title: "Add to the canvas",
            body: "Add card creates a new note. Vault note pulls in an existing file. Add image inserts a photo. You can also drop images onto the canvas."
        ),
        CanvasTourStep(
            id: .selectedCard,
            title: "Note and image cards",
            body: "Tap a card to select it. Drag to move, use the corners to resize, and drag from the edge dots to connect cards with lines."
        ),
        CanvasTourStep(
            id: .zoomCluster,
            title: "Zoom and canvas settings",
            body: "Zoom in and out, reset to 100%, or fit all cards on screen. Open Canvas settings to switch dark or light mode and toggle the dot grid."
        ),
        CanvasTourStep(
            id: .timelapseWand,
            title: "Timelapse playback",
            body: "Replay how your canvas grew over time. Cards and connections appear in the order you created them."
        ),
        CanvasTourStep(
            id: .historyCluster,
            title: "Undo and redo",
            body: "Every move, resize, and connection is tracked. Step backward or forward without leaving the canvas."
        ),
        CanvasTourStep(
            id: .canvasStatusBar,
            title: "Canvas status",
            body: "The zoom readout shows your current magnification. The backlink count shows how many notes elsewhere link to cards on this canvas."
        ),
        CanvasTourStep(
            id: .documentMenu,
            title: "Export and more",
            body: "Bookmark this canvas or open the menu to export as PNG, split the view, open the graph, or browse version history."
        ),
    ]
}

// MARK: - Controller

@MainActor
@Observable
final class CanvasTourController {
    var isPresented = false
    private(set) var stepIndex = 0
    private(set) var frames: [CanvasTourAnchorID: CGRect] = [:]

    var steps: [CanvasTourStep] { CanvasTourCopy.steps }

    var currentStep: CanvasTourStep? {
        guard steps.indices.contains(stepIndex) else { return nil }
        return steps[stepIndex]
    }

    var currentSpotlight: CGRect? {
        guard let step = currentStep else { return nil }
        return frames[step.id]
    }

    func updateFrames(_ frames: [CanvasTourAnchorID: CGRect]) {
        self.frames = frames
    }

    func start() {
        stepIndex = 0
        isPresented = true
    }

    func close() {
        isPresented = false
    }

    func next() {
        if stepIndex < steps.count - 1 {
            stepIndex += 1
        } else {
            close()
        }
    }

    func back() {
        stepIndex = max(0, stepIndex - 1)
    }

    func goToStep(_ index: Int) {
        stepIndex = min(max(0, index), steps.count - 1)
    }

    /// Selects a card or edge so spotlight targets exist for interactive steps.
    func prepareStep(store: CanvasStore, canvasSize: CGSize) {
        guard let step = currentStep else { return }
        switch step.id {
        case .selectedCard:
            store.endContentEdit()
            store.selectedEdgeID = nil
            if store.selectedCardID == nil, let first = store.cards.first {
                store.selectedCardID = first.id
            }
            if let cardID = store.selectedCardID,
               let card = store.cards.first(where: { $0.id == cardID }) {
                store.zoomToCard(card, canvasSize: canvasSize)
            }
        case .canvasSurface, .bottomToolbar, .zoomCluster, .timelapseWand, .historyCluster, .canvasStatusBar:
            store.endContentEdit()
            store.selectedEdgeID = nil
            store.selectedCardID = nil
        default:
            break
        }
    }
}

// MARK: - Overlay

struct CanvasTourOverlay: View {
    @Bindable var controller: CanvasTourController
    var onStepChange: ((CanvasTourStep) -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    private let cardWidth: CGFloat = 320
    private let pad: CGFloat = 8

    var body: some View {
        if controller.isPresented, let step = controller.currentStep {
            GeometryReader { geo in
                let spotlight = paddedSpotlight(controller.currentSpotlight)
                ZStack(alignment: .topLeading) {
                    tourScrim(in: geo.size, spotlight: spotlight)
                        .ignoresSafeArea()

                    tooltipCard(step: step, containerSize: geo.size, spotlight: spotlight)
                }
            }
            .transition(.opacity)
            .zIndex(500)
            .onChange(of: controller.stepIndex) { _, _ in
                if let step = controller.currentStep {
                    onStepChange?(step)
                }
            }
            .onAppear {
                onStepChange?(step)
            }
        }
    }

    private func paddedSpotlight(_ rect: CGRect?) -> CGRect? {
        guard let rect else { return nil }
        return rect.insetBy(dx: -pad, dy: -pad)
    }

    @ViewBuilder
    private func tourScrim(in size: CGSize, spotlight: CGRect?) -> some View {
        if let spotlight {
            Canvas { context, canvasSize in
                var path = Path(CGRect(origin: .zero, size: canvasSize))
                path.addRoundedRect(
                    in: spotlight,
                    cornerSize: CGSize(width: 10, height: 10)
                )
                context.fill(
                    path,
                    with: .color(.black.opacity(0.52)),
                    style: FillStyle(eoFill: true)
                )
            }
            .frame(width: size.width, height: size.height)
        } else {
            Color.black.opacity(0.52)
        }
    }

    private func tooltipCard(step: CanvasTourStep, containerSize: CGSize, spotlight: CGRect?) -> some View {
        let position = cardOrigin(containerSize: containerSize, spotlight: spotlight)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button {
                    controller.close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppColors.textMuted)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close tutorial")
            }

            Text("Step \(controller.stepIndex + 1) of \(controller.steps.count)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppColors.textMuted)
                .textCase(.uppercase)
                .tracking(1.2)

            Text(step.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppColors.textPrimary)
                .padding(.top, 6)

            Text(step.body)
                .font(.system(size: 13))
                .foregroundStyle(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)

            HStack(spacing: 6) {
                ForEach(Array(controller.steps.enumerated()), id: \.offset) { index, _ in
                    Button {
                        controller.goToStep(index)
                    } label: {
                        Capsule()
                            .fill(index == controller.stepIndex ? AppColors.textPrimary : AppColors.borderSubtle)
                            .frame(width: index == controller.stepIndex ? 18 : 6, height: 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Go to step \(index + 1)")
                }
            }
            .padding(.top, 14)

            HStack {
                Button("Skip tour") {
                    controller.close()
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppColors.textMuted)
                .buttonStyle(.plain)

                Spacer()

                Button {
                    controller.back()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain)
                .disabled(controller.stepIndex == 0)
                .opacity(controller.stepIndex == 0 ? 0.4 : 1)

                Button {
                    controller.next()
                } label: {
                    Label(
                        controller.stepIndex == controller.steps.count - 1 ? "Done" : "Next",
                        systemImage: controller.stepIndex == controller.steps.count - 1 ? "checkmark" : "chevron.right"
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .tint(OnboardingColors.accent(for: colorScheme))
            }
            .padding(.top, 12)
        }
        .padding(16)
        .frame(width: cardWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppColors.overlayPanel)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppColors.floatingChromeBorder, lineWidth: 1)
                )
        )
        .shadow(color: AppColors.floatingChromeShadow, radius: 24, y: 10)
        .position(x: position.x + cardWidth / 2, y: position.y + estimatedCardHeight / 2)
    }

    private var estimatedCardHeight: CGFloat { 210 }

    private func cardOrigin(containerSize: CGSize, spotlight: CGRect?) -> CGPoint {
        guard let spotlight else {
            return CGPoint(x: (containerSize.width - cardWidth) / 2, y: (containerSize.height - estimatedCardHeight) / 2)
        }
        var top = spotlight.maxY + 14
        if top + estimatedCardHeight > containerSize.height - 16 {
            top = max(16, spotlight.minY - estimatedCardHeight - 14)
        }
        var left = spotlight.midX - cardWidth / 2
        left = min(max(16, left), containerSize.width - cardWidth - 16)
        return CGPoint(x: left, y: top)
    }
}

// MARK: - Frame resolution

struct CanvasTourFrameResolver: ViewModifier {
    @Bindable var controller: CanvasTourController

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(CanvasTourAnchorKey.self) { anchors in
            GeometryReader { proxy in
                Color.clear
                    .onAppear { resolve(proxy: proxy, anchors: anchors) }
                    .onChange(of: controller.isPresented) { _, _ in
                        resolve(proxy: proxy, anchors: anchors)
                    }
                    .onChange(of: controller.stepIndex) { _, _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            resolve(proxy: proxy, anchors: anchors)
                        }
                    }
            }
        }
    }

    private func resolve(proxy: GeometryProxy, anchors: [CanvasTourAnchorID: Anchor<CGRect>]) {
        var frames: [CanvasTourAnchorID: CGRect] = [:]
        for (id, anchor) in anchors {
            frames[id] = proxy[anchor]
        }
        controller.updateFrames(frames)
    }
}

extension View {
    func canvasTourFrameResolver(_ controller: CanvasTourController) -> some View {
        modifier(CanvasTourFrameResolver(controller: controller))
    }
}
