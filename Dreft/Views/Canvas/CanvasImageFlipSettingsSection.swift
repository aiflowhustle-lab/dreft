import SwiftUI

struct CanvasImageFlipSettingsSection: View {
    @AppStorage(CanvasImageFlipPreferences.timelapseFlipCountKey)
    private var timelapseFlipCount = CanvasImageFlipPreferences.defaultTimelapseFlipCount

    @AppStorage(CanvasImageFlipPreferences.characterBuildFlipCountKey)
    private var characterBuildFlipCount = CanvasImageFlipPreferences.defaultCharacterBuildFlipCount

    @AppStorage(CanvasImageCardLifePreferences.enabledKey)
    private var imageCornerLifeEnabled = CanvasImageCardLifePreferences.defaultEnabled

    @AppStorage(CanvasImageCardLifePreferences.speedKey)
    private var imageBorderLifeSpeed = CanvasImageCardLifePreferences.defaultSpeed

    @AppStorage(CanvasImageCardLifePreferences.sizeKey)
    private var imageBorderLifeSize = CanvasImageCardLifePreferences.defaultSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Image cards")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColors.textPrimary)

            Toggle("Animate image borders", isOn: $imageCornerLifeEnabled)
                .toggleStyle(.switch)

            if imageCornerLifeEnabled {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Border pulse speed")
                        Spacer()
                        Text(String(format: "%.1f×", imageBorderLifeSpeed))
                            .foregroundStyle(AppColors.textSecondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $imageBorderLifeSpeed,
                        in: CanvasImageCardLifePreferences.minSpeed...CanvasImageCardLifePreferences.maxSpeed
                    )

                    HStack {
                        Text("Pulse length")
                        Spacer()
                        Text(String(format: "%.0f%%", imageBorderLifeSize * 100))
                            .foregroundStyle(AppColors.textSecondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $imageBorderLifeSize,
                        in: CanvasImageCardLifePreferences.minSize...CanvasImageCardLifePreferences.maxSize
                    )
                }
            }

            flipStepper(
                title: "Timelapse flips",
                value: $timelapseFlipCount,
                max: CanvasImageFlipPreferences.maxTimelapseFlipCount
            )

            flipStepper(
                title: "Character build flips",
                value: $characterBuildFlipCount,
                max: CanvasImageFlipPreferences.maxCharacterBuildFlipCount
            )

            Text("A soft pink pulse (#FFDCE2) travels around image card borders. Pulse length is how far the highlight runs along the edge (100% ≈ 10% of a full border lap). Speed is the loop rate (1× = about 2.8s per lap).")
                .font(.system(size: 11.5))
                .foregroundStyle(AppColors.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func flipStepper(title: String, value: Binding<Int>, max: Int) -> some View {
        Stepper(value: value, in: CanvasImageFlipPreferences.minFlipCount...max) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue == 0 ? "Off" : "\(value.wrappedValue)")
                    .foregroundStyle(AppColors.textSecondary)
                    .monospacedDigit()
            }
        }
    }
}
