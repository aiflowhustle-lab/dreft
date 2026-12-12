import SwiftUI

struct CharacterBuilderSheet: View {
    let imageCard: CanvasCard
    let existingSpokeCards: [CanvasCard]
    var vaultURL: URL?
    let onCancel: () -> Void
    let onCreate: (CharacterBuilderInput) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var characterName: String
    @State private var fields: [CharacterBuilderFieldInput]
    @State private var stepIndex: Int = 0
    @State private var portraitFlipDegrees: Double = 0
    @State private var portraitFlipTask: Task<Void, Never>?
    @FocusState private var focusedStep: FocusTarget?

    private let isEditingExisting: Bool

    private enum FocusTarget: Hashable {
        case name
        case field(UUID)
    }

    init(
        imageCard: CanvasCard,
        existingSpokeCards: [CanvasCard] = [],
        vaultURL: URL? = nil,
        onCancel: @escaping () -> Void,
        onCreate: @escaping (CharacterBuilderInput) -> Void
    ) {
        self.imageCard = imageCard
        self.existingSpokeCards = existingSpokeCards
        self.vaultURL = vaultURL
        self.onCancel = onCancel
        self.onCreate = onCreate
        isEditingExisting = !existingSpokeCards.isEmpty

        let defaultName = imageCard.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        _characterName = State(initialValue: defaultName)

        let sortedSpokes = Self.sortedSpokeCards(existingSpokeCards, around: imageCard)
        var initialFields = sortedSpokes.map { card in
            CharacterBuilderFieldInput(
                text: Self.noteText(from: card),
                linkedSpokeCardID: card.id
            )
        }
        initialFields.append(CharacterBuilderFieldInput())
        _fields = State(initialValue: initialFields)
    }

    private var totalSteps: Int { 1 + fields.count }

    private var isNameStep: Bool { stepIndex == 0 }

    private var spokeFieldIndex: Int? {
        guard !isNameStep else { return nil }
        return stepIndex - 1
    }

    private var canCreate: Bool {
        !characterName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filledSpokeCount: Int {
        fields.filter { !$0.isBlank }.count
    }

    private var newSpokeCount: Int {
        fields.filter { !$0.isBlank && !$0.isLinked }.count
    }

    private var canGoBack: Bool { stepIndex > 0 }

    private var primaryActionTitle: String {
        if isEditingExisting {
            newSpokeCount > 0 ? "Add to character" : "Save character"
        } else {
            "Create character"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CharacterBuilderPortraitHero(
                    imageCard: imageCard,
                    vaultURL: vaultURL,
                    flipDegrees: portraitFlipDegrees
                )
                .padding(.top, 8)
                .padding(.horizontal, 24)

                stepProgress
                    .padding(.horizontal, 24)
                    .padding(.top, 14)

                stepContent
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 12)

                Spacer(minLength: 0)

                bottomBar
            }
            .background(AppColors.canvasBackground)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 680)
        #endif
        .onAppear {
            startPortraitFlipLoop()
            focusCurrentStep()
        }
        .onChange(of: stepIndex) { _, _ in
            focusCurrentStep()
        }
        .onDisappear {
            portraitFlipTask?.cancel()
            portraitFlipTask = nil
        }
    }

    private var stepProgress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Step \(stepIndex + 1) of \(totalSteps)")
                    .font(OnboardingTypography.body(size: 12, weight: .medium))
                    .foregroundStyle(AppColors.textMuted)
                Spacer()
                if filledSpokeCount > 0 {
                    Text("\(filledSpokeCount) note\(filledSpokeCount == 1 ? "" : "s")")
                        .font(OnboardingTypography.body(size: 12, weight: .medium))
                        .foregroundStyle(AppColors.textSecondary)
                }
            }

            ProgressView(value: Double(stepIndex + 1), total: Double(totalSteps))
                .tint(AppColors.textPrimary)

            Text(stepSubtitle)
                .font(OnboardingTypography.body(size: 14))
                .foregroundStyle(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var stepSubtitle: String {
        if isNameStep {
            if isEditingExisting {
                return "Update the name anytime. Create is always available below."
            }
            return "Add a name first. Notes are optional — create when you're ready."
        }
        if let spokeFieldIndex, fields[spokeFieldIndex].isLinked {
            return "Edit this note or tap Next to add another."
        }
        return "One line is enough. Next adds another empty note."
    }

    @ViewBuilder
    private var stepContent: some View {
        if isNameStep {
            VStack(alignment: .leading, spacing: 8) {
                Text("Character name")
                    .font(OnboardingTypography.display(size: 22, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                CharacterBuilderField(
                    label: "Character name",
                    text: $characterName,
                    placeholder: "Roxana"
                )
                .focused($focusedStep, equals: .name)
            }
        } else if let spokeFieldIndex {
            VStack(alignment: .leading, spacing: 8) {
                Text(noteStepTitle(for: spokeFieldIndex))
                    .font(OnboardingTypography.display(size: 22, weight: .bold))
                    .foregroundStyle(AppColors.textPrimary)
                CharacterBuilderField(
                    label: noteStepTitle(for: spokeFieldIndex),
                    text: $fields[spokeFieldIndex].text,
                    placeholder: "One line about this character…"
                )
                .focused($focusedStep, equals: .field(fields[spokeFieldIndex].id))
            }
        }
    }

    private func noteStepTitle(for index: Int) -> String {
        if fields[index].isLinked {
            return "Note \(index + 1)"
        }
        let newIndex = fields.prefix(index + 1).filter { !$0.isLinked }.count
        return "New note \(newIndex)"
    }

    private func goNext() {
        if stepIndex >= totalSteps - 1 {
            fields.append(CharacterBuilderFieldInput())
        }
        stepIndex += 1
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            Divider()
                .overlay(AppColors.border.opacity(0.6))

            HStack(spacing: 12) {
                Button(action: goBack) {
                    Text("Back")
                        .font(.system(size: 15))
                        .foregroundStyle(canGoBack ? AppColors.textSecondary : AppColors.textMuted)
                        .frame(height: 48)
                        .padding(.horizontal, 24)
                }
                .buttonStyle(.plain)
                .disabled(!canGoBack)

                Spacer()

                SeamlessPrimaryButton(title: "Next", enabled: true, fullWidth: false, action: goNext)
            }

            SeamlessPrimaryButton(title: primaryActionTitle, enabled: canCreate) {
                submit()
            }

            SeamlessGhostButton(title: "Cancel", action: onCancel)
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(AppColors.canvasBackground)
    }

    private func focusCurrentStep() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if isNameStep {
                focusedStep = .name
            } else if let spokeFieldIndex {
                focusedStep = .field(fields[spokeFieldIndex].id)
            }
        }
    }

    private func goBack() {
        guard canGoBack else { return }
        stepIndex -= 1
    }

    private func startPortraitFlipLoop() {
        portraitFlipTask?.cancel()
        guard !reduceMotion else { return }

        portraitFlipTask = Task { @MainActor in
            while !Task.isCancelled {
                withAnimation(
                    CanvasImageFlipPreferences.flipAnimation(
                        duration: CanvasImageFlipPreferences.secondsPerFlip
                    )
                ) {
                    portraitFlipDegrees += 180
                }
                let waitMs = Int(CanvasImageFlipPreferences.secondsPerFlip * 1000)
                    + CanvasImageFlipPreferences.flipCompletionBufferMs
                try? await Task.sleep(for: .milliseconds(waitMs))
            }
        }
    }

    private func submit() {
        portraitFlipTask?.cancel()
        onCreate(
            CharacterBuilderInput(
                characterName: characterName,
                fields: fields
            )
        )
    }

    private static func noteText(from card: CanvasCard) -> String {
        card.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sortedSpokeCards(_ cards: [CanvasCard], around imageCard: CanvasCard) -> [CanvasCard] {
        let center = CGPoint(
            x: imageCard.x + imageCard.width / 2,
            y: imageCard.y + imageCard.height / 2
        )
        return cards.sorted { lhs, rhs in
            let lhsAngle = angle(from: center, to: cardCenter(lhs))
            let rhsAngle = angle(from: center, to: cardCenter(rhs))
            if lhsAngle != rhsAngle { return lhsAngle < rhsAngle }
            return (lhs.createdAt ?? .distantPast) < (rhs.createdAt ?? .distantPast)
        }
    }

    private static func cardCenter(_ card: CanvasCard) -> CGPoint {
        CGPoint(x: card.x + card.width / 2, y: card.y + card.height / 2)
    }

    private static func angle(from center: CGPoint, to point: CGPoint) -> CGFloat {
        atan2(point.y - center.y, point.x - center.x)
    }
}

private struct CharacterBuilderPortraitHero: View {
    let imageCard: CanvasCard
    var vaultURL: URL?
    let flipDegrees: Double

    #if os(iOS)
    private let heroHeight: CGFloat = 200
    #else
    private let heroHeight: CGFloat = 180
    #endif

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.06),
                            Color.white.opacity(0.02),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(AppColors.border.opacity(0.8), lineWidth: 1)
                )

            portraitFrame
                .padding(16)
        }
        .frame(height: heroHeight)
        .accessibilityLabel("Character portrait preview")
    }

    private var portraitFrame: some View {
        let aspect = max(0.55, min(1.4, imageCard.width / max(imageCard.height, 1)))
        let frameWidth = min(heroHeight * aspect * 0.82, 150)
        let frameHeight = frameWidth / aspect

        return RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.04))
            .overlay {
                CanvasLazyCardImage(
                    cardID: imageCard.id,
                    content: imageCard.content,
                    vaultURL: vaultURL,
                    allowLoad: true,
                    cacheRevision: 0,
                    onLoaded: {}
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )
            .frame(width: frameWidth, height: frameHeight)
            .canvasCardFlipReveal(degrees: flipDegrees)
    }
}

private struct CharacterBuilderField: View {
    let label: String
    @Binding var text: String
    let placeholder: String

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(
            "",
            text: $text,
            prompt: Text(placeholder).foregroundStyle(AppColors.textMuted.opacity(0.7)),
            axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(OnboardingTypography.body(size: 16))
        .foregroundStyle(AppColors.textPrimary)
        .lineLimit(1...3)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(minHeight: 52, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppColors.canvasBackground.opacity(0.65))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            isFocused ? AppColors.textPrimary.opacity(0.35) : AppColors.border,
                            lineWidth: 1
                        )
                )
        )
        .focused($isFocused)
        .accessibilityLabel(label)
    }
}
