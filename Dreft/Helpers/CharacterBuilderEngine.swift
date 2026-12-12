import CoreGraphics
import Foundation

struct CharacterBuilderFieldInput: Identifiable, Hashable {
    let id: UUID
    var text: String
    /// When set, this row edits an existing note on the board instead of creating a new one.
    var linkedSpokeCardID: String?

    init(id: UUID = UUID(), text: String = "", linkedSpokeCardID: String? = nil) {
        self.id = id
        self.text = text
        self.linkedSpokeCardID = linkedSpokeCardID
    }

    var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isLinked: Bool { linkedSpokeCardID != nil }
}

struct CharacterBuilderInput {
    var characterName: String
    var fields: [CharacterBuilderFieldInput]
    /// World-space center for the portrait on first build (no existing spokes).
    var layoutCenter: CGPoint?

    var activeFields: [CharacterBuilderFieldInput] {
        fields.filter { !$0.isBlank }
    }

    /// Spoke rows that should create new canvas cards.
    var newActiveFields: [CharacterBuilderFieldInput] {
        activeFields.filter { !$0.isLinked }
    }

    /// Spoke rows that update notes already on the board.
    var linkedActiveFields: [CharacterBuilderFieldInput] {
        activeFields.filter { $0.isLinked }
    }
}

struct CharacterBuilderRevealStep: Equatable {
    let cardID: String
    let edgeID: String?
}

struct CharacterBuilderResult {
    let imageCardID: String
    let imageFrame: CGRect
    let noteCards: [CanvasCard]
    let edges: [CanvasEdge]
    let revealSteps: [CharacterBuilderRevealStep]
    let existingSpokeCardIDs: Set<String>

    var boardCardIDs: Set<String> {
        Set([imageCardID] + noteCards.map(\.id))
    }

    var allBoardCardIDs: Set<String> {
        boardCardIDs.union(existingSpokeCardIDs)
    }

    /// World-space bounds for the portrait plus every spoke card.
    func boardBounds(existingSpokeCards: [CanvasCard]) -> CGRect {
        var bounds = imageFrame

        for card in noteCards {
            bounds = bounds.union(CGRect(x: card.x, y: card.y, width: card.width, height: card.height))
        }
        for card in existingSpokeCards where existingSpokeCardIDs.contains(card.id) {
            bounds = bounds.union(CGRect(x: card.x, y: card.y, width: card.width, height: card.height))
        }

        guard !bounds.isNull else { return bounds }
        return bounds.insetBy(dx: -36, dy: -36)
    }
}

enum CharacterBuilderEngine {
    static func build(
        input: CharacterBuilderInput,
        imageCard: CanvasCard,
        existingSpokeCards: [CanvasCard] = []
    ) throws -> CharacterBuilderResult {
        let trimmedName = input.characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw CharacterBuilderError.missingCharacterName
        }

        let newFields = input.newActiveFields
        let layoutCenter = input.layoutCenter
        let targetImageFrame: CGRect
        if existingSpokeCards.isEmpty, let layoutCenter {
            targetImageFrame = frame(for: imageCard, centeredOn: layoutCenter)
        } else {
            targetImageFrame = centeredImageFrame(for: imageCard)
        }
        let layoutSpec = CharacterBuilderTemplate.loadLayoutSpec()
        let userCenter = CGPoint(x: targetImageFrame.midX, y: targetImageFrame.midY)
        let scale = Self.layoutScale(for: targetImageFrame, spec: layoutSpec)
        let spokes = CharacterBuilderTemplate.availableSpokeLayouts(
            forNewCount: newFields.count,
            spec: layoutSpec,
            imageCenter: userCenter,
            scale: scale,
            existingNotes: existingSpokeCards
        )
        let palette = layoutSpec?.palette ?? CharacterBuilderTemplate.defaultPaletteForBuild
        let existingCount = existingSpokeCards.count

        var noteCards: [CanvasCard] = []
        var edges: [CanvasEdge] = []
        var revealSteps: [CharacterBuilderRevealStep] = []

        for (index, field) in newFields.enumerated() {
            guard index < spokes.count else { break }
            let spoke = spokes[index]
            let color = palette[(existingCount + index) % palette.count]

            let rawValue = field.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let noteBody = rawValue

            let scaledOffset = CGPoint(
                x: spoke.offsetFromImageCenter.x * scale,
                y: spoke.offsetFromImageCenter.y * scale
            )
            let noteSize = CGSize(
                width: max(120, spoke.size.width * scale),
                height: max(48, spoke.size.height * scale)
            )
            let noteCenter = CGPoint(
                x: userCenter.x + scaledOffset.x,
                y: userCenter.y + scaledOffset.y
            )

            let cardID = UUID().uuidString
            let card = CanvasCard(
                id: cardID,
                kind: .note,
                x: noteCenter.x - noteSize.width / 2,
                y: noteCenter.y - noteSize.height / 2,
                width: noteSize.width,
                height: noteSize.height,
                content: noteBody,
                colorHex: color,
                createdAt: Date(),
                usesManualHeight: true
            )
            noteCards.append(card)

            let edge = CanvasEdge(
                fromID: imageCard.id,
                fromSide: spoke.fromSide,
                toID: cardID,
                toSide: spoke.toSide,
                direction: .unidirectional,
                colorHex: color,
                createdAt: Date()
            )
            edges.append(edge)
            revealSteps.append(CharacterBuilderRevealStep(cardID: cardID, edgeID: edge.id))
        }

        return CharacterBuilderResult(
            imageCardID: imageCard.id,
            imageFrame: targetImageFrame,
            noteCards: noteCards,
            edges: edges,
            revealSteps: revealSteps,
            existingSpokeCardIDs: Set(existingSpokeCards.map(\.id))
        )
    }

    /// Keeps spoke distance close to the template so the board fits on screen.
    private static func layoutScale(for imageFrame: CGRect, spec: CharacterBuilderTemplate.LayoutSpec?) -> CGFloat {
        guard let spec else { return 1 }
        let raw = min(
            imageFrame.width / spec.templateImageSize.width,
            imageFrame.height / spec.templateImageSize.height
        )
        return min(max(raw, 0.7), 1.12)
    }

    static func centeredImageFrame(for imageCard: CanvasCard) -> CGRect {
        frame(
            for: imageCard,
            centeredOn: CGPoint(
                x: imageCard.x + imageCard.width / 2,
                y: imageCard.y + imageCard.height / 2
            )
        )
    }

    static func frame(for imageCard: CanvasCard, centeredOn center: CGPoint) -> CGRect {
        CGRect(
            x: center.x - imageCard.width / 2,
            y: center.y - imageCard.height / 2,
            width: imageCard.width,
            height: imageCard.height
        )
    }
}

enum CharacterBuilderError: LocalizedError {
    case missingCharacterName

    var errorDescription: String? {
        switch self {
        case .missingCharacterName:
            return "Enter a character name before building."
        }
    }
}
