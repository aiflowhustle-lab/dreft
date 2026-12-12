import CoreGraphics
import Foundation

/// Layout geometry and color palette extracted from the bundled reference canvas.
/// Field labels are not tied to template slots — only spacing, sizes, and colors.
enum CharacterBuilderTemplate {
    static let bundledFileName = "CharacterBoard.template"

    struct SpokeLayout {
        let offsetFromImageCenter: CGPoint
        let size: CGSize
        let cardColorHex: String
        let edgeColorHex: String
        let fromSide: CanvasSide
        let toSide: CanvasSide
        let angleRadians: CGFloat
        let distance: CGFloat
    }

    struct LayoutSpec {
        let templateImageSize: CGSize
        let noteSize: CGSize
        let spokeLayouts: [SpokeLayout]
        let palette: [String]
    }

    static func loadBundledSnapshot() -> CanvasDocumentSnapshot? {
        guard let url = Bundle.main.url(
            forResource: bundledFileName,
            withExtension: "canvas"
        ) else {
            return nil
        }
        return VaultFilesystem.readCanvas(at: url)
    }

    static func loadLayoutSpec() -> LayoutSpec? {
        guard let snapshot = loadBundledSnapshot(),
              let spec = layoutSpec(from: snapshot) else {
            return nil
        }
        return spec
    }

    static func spokeLayouts(forCount count: Int, spec: LayoutSpec?) -> [SpokeLayout] {
        availableSpokeLayouts(
            forNewCount: count,
            spec: spec,
            imageCenter: .zero,
            scale: 1,
            existingNotes: []
        )
    }

    /// Picks template slots that are not already occupied by existing spoke cards.
    static func availableSpokeLayouts(
        forNewCount count: Int,
        spec: LayoutSpec?,
        imageCenter: CGPoint,
        scale: CGFloat,
        existingNotes: [CanvasCard]
    ) -> [SpokeLayout] {
        guard count > 0 else { return [] }

        let allSlots: [SpokeLayout]
        let palette: [String]
        let noteSize: CGSize

        if let spec, !spec.spokeLayouts.isEmpty {
            allSlots = spec.spokeLayouts
            palette = spec.palette
            noteSize = spec.noteSize
        } else {
            allSlots = fallbackSpokeLayouts(forCount: 8)
            palette = defaultPalette
            noteSize = CGSize(width: 180, height: 56)
        }

        let threshold = max(96, noteSize.width * 0.5 * max(scale, 0.75))

        func slotWorldCenter(_ slot: SpokeLayout) -> CGPoint {
            CGPoint(
                x: imageCenter.x + slot.offsetFromImageCenter.x * scale,
                y: imageCenter.y + slot.offsetFromImageCenter.y * scale
            )
        }

        func isOccupied(_ slot: SpokeLayout) -> Bool {
            let slotCenter = slotWorldCenter(slot)
            return existingNotes.contains { note in
                let noteCenter = cardCenter(note)
                return hypot(noteCenter.x - slotCenter.x, noteCenter.y - slotCenter.y) < threshold
            }
        }

        let available = allSlots.filter { !isOccupied($0) }

        if count <= available.count {
            return pickEvenly(from: available, count: count)
        }

        var result = available
        let needed = count - available.count
        let occupiedAngles =
            existingNotes.map { clockwiseAngleFromTop(center: imageCenter, point: cardCenter($0)) }
            + allSlots.filter(isOccupied).map(\.angleRadians)
        let avgDistance = allSlots.map(\.distance).reduce(0, +) / CGFloat(max(allSlots.count, 1))

        result.append(contentsOf: generateSpokeLayouts(
            count: needed,
            avoidingAngles: occupiedAngles,
            distance: avgDistance,
            noteSize: noteSize,
            palette: palette,
            startPaletteIndex: existingNotes.count + available.count
        ))
        return Array(result.prefix(count))
    }

    private static func generateSpokeLayouts(
        count: Int,
        avoidingAngles: [CGFloat],
        distance: CGFloat,
        noteSize: CGSize,
        palette: [String],
        startPaletteIndex: Int
    ) -> [SpokeLayout] {
        guard count > 0 else { return [] }

        let sampleCount = max(count * 6, 24)
        let candidates = (0..<sampleCount).map { index in
            CGFloat(index) / CGFloat(sampleCount) * 2 * .pi
        }
        let sorted = candidates.sorted { lhs, rhs in
            minAngularClearance(lhs, occupied: avoidingAngles) > minAngularClearance(rhs, occupied: avoidingAngles)
        }

        return sorted.prefix(count).enumerated().map { index, angle in
            let color = palette[(startPaletteIndex + index) % palette.count]
            let sides = connectionSides(forAngleRadians: angle)
            return SpokeLayout(
                offsetFromImageCenter: CGPoint(x: sin(angle) * distance, y: -cos(angle) * distance),
                size: noteSize,
                cardColorHex: color,
                edgeColorHex: color,
                fromSide: sides.image,
                toSide: sides.note,
                angleRadians: angle,
                distance: distance
            )
        }
    }

    private static func minAngularClearance(_ angle: CGFloat, occupied: [CGFloat]) -> CGFloat {
        guard !occupied.isEmpty else { return .pi }
        return occupied.map { angularDistance(angle, $0) }.min() ?? .pi
    }

    private static func angularDistance(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        var delta = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
        if delta > .pi { delta = 2 * .pi - delta }
        return delta
    }

    static func layoutSpec(from snapshot: CanvasDocumentSnapshot) -> LayoutSpec? {
        guard let imageCard = snapshot.cards.first(where: { $0.kind == .image }) else { return nil }

        let spokes = snapshot.edges.filter {
            $0.fromID == imageCard.id && $0.toID != nil
        }
        let notePairs = spokes.compactMap { edge -> (CanvasCard, CanvasEdge)? in
            guard let toID = edge.toID,
                  let note = snapshot.cards.first(where: { $0.id == toID && $0.kind == .note }) else {
                return nil
            }
            return (note, edge)
        }
        guard !notePairs.isEmpty else { return nil }

        let imageCenter = cardCenter(imageCard)
        let sorted = notePairs.sorted { lhs, rhs in
            clockwiseAngleFromTop(center: imageCenter, point: cardCenter(lhs.0))
                < clockwiseAngleFromTop(center: imageCenter, point: cardCenter(rhs.0))
        }

        let spokeLayouts: [SpokeLayout] = sorted.map { note, edge in
            let noteCenter = cardCenter(note)
            let dx = noteCenter.x - imageCenter.x
            let dy = noteCenter.y - imageCenter.y
            let angle = clockwiseAngleFromTop(center: imageCenter, point: noteCenter)
            let cardColor = note.colorHex ?? "#53DFDD"
            return SpokeLayout(
                offsetFromImageCenter: CGPoint(x: dx, y: dy),
                size: CGSize(width: note.width, height: note.height),
                cardColorHex: cardColor,
                edgeColorHex: edge.colorHex ?? cardColor,
                fromSide: edge.fromSide,
                toSide: edge.toSide ?? .left,
                angleRadians: angle,
                distance: hypot(dx, dy)
            )
        }

        let palette = spokeLayouts.map(\.cardColorHex)
        let avgWidth = spokeLayouts.map(\.size.width).reduce(0, +) / CGFloat(spokeLayouts.count)
        let avgHeight = spokeLayouts.map(\.size.height).reduce(0, +) / CGFloat(spokeLayouts.count)

        return LayoutSpec(
            templateImageSize: CGSize(width: imageCard.width, height: imageCard.height),
            noteSize: CGSize(width: avgWidth, height: avgHeight),
            spokeLayouts: spokeLayouts,
            palette: palette.isEmpty ? defaultPalette : palette
        )
    }

    static let defaultPaletteForBuild = defaultPalette

    private static let defaultPalette = [
        "#C7FFB5", "#E9ED37", "#53DFDD", "#E9973F",
        "#FF98F2", "#A882FF", "#FB464C", "#44CF6E",
    ]

    private static func pickEvenly(from layouts: [SpokeLayout], count: Int) -> [SpokeLayout] {
        guard count > 0, !layouts.isEmpty else { return [] }
        if count >= layouts.count { return layouts }
        return (0..<count).map { index in
            let sourceIndex = (index * layouts.count) / count
            return layouts[sourceIndex]
        }
    }

    private static func fallbackSpokeLayouts(forCount count: Int) -> [SpokeLayout] {
        let noteSize = CGSize(width: 180, height: 56)
        let distance: CGFloat = 280
        let startAngle: CGFloat = -.pi / 2

        return (0..<count).map { index in
            let angle = startAngle + (2 * .pi * CGFloat(index) / CGFloat(count))
            let color = defaultPalette[index % defaultPalette.count]
            let sides = connectionSides(forAngleRadians: angle)
            return SpokeLayout(
                offsetFromImageCenter: CGPoint(
                    x: sin(angle) * distance,
                    y: -cos(angle) * distance
                ),
                size: noteSize,
                cardColorHex: color,
                edgeColorHex: color,
                fromSide: sides.image,
                toSide: sides.note,
                angleRadians: angle,
                distance: distance
            )
        }
    }

    private static func connectionSides(forAngleRadians angle: CGFloat) -> (image: CanvasSide, note: CanvasSide) {
        let degrees = (angle * 180 / .pi).truncatingRemainder(dividingBy: 360)
        let normalized = degrees < 0 ? degrees + 360 : degrees

        switch normalized {
        case 337.5..<360, 0..<22.5:
            return (.right, .left)
        case 22.5..<67.5:
            return (.bottom, .top)
        case 67.5..<112.5:
            return (.bottom, .top)
        case 112.5..<157.5:
            return (.left, .right)
        case 157.5..<202.5:
            return (.left, .right)
        case 202.5..<247.5:
            return (.top, .bottom)
        case 247.5..<292.5:
            return (.top, .bottom)
        default:
            return (.right, .left)
        }
    }

    private static func cardCenter(_ card: CanvasCard) -> CGPoint {
        CGPoint(x: card.x + card.width / 2, y: card.y + card.height / 2)
    }

    /// 0 at top, increasing clockwise.
    private static func clockwiseAngleFromTop(center: CGPoint, point: CGPoint) -> CGFloat {
        let dx = point.x - center.x
        let dy = point.y - center.y
        var angle = atan2(dy, dx) + .pi / 2
        if angle < 0 { angle += 2 * .pi }
        if angle >= 2 * .pi { angle -= 2 * .pi }
        return angle
    }
}
