import CoreGraphics
import Foundation

/// Canvas-first starter workspace seeded during onboarding.
struct OnboardingStarterPack {
    struct Note {
        let relativePath: String
        let content: String
    }

    let notes: [Note]
    let canvasRelativePath: String
    let canvas: CanvasDocumentSnapshot

    static func make(worldName: String, creatorType: CreatorType) -> OnboardingStarterPack {
        switch creatorType {
        case .webtoon:
            return webtoonPack(worldName: worldName)
        case .story:
            return novelistPack(worldName: worldName)
        case .campaign:
            return campaignPack(worldName: worldName)
        case .notes:
            return worldbuilderPack(worldName: worldName)
        }
    }

    // MARK: - Webtoon (horizontal episode board)

    private static func webtoonPack(worldName: String) -> OnboardingStarterPack {
        let cast = "Main Cast"
        let episode = "Episode 1 — Cold Open"
        let location = "Harbor District"

        let notes: [Note] = [
            Note(
                relativePath: md(cast),
                content: """
                # \(cast)

                Your lead characters — relationships, visual refs, and voice notes.

                **Next episode:** [[\(episode)]]
                **Key location:** [[\(location)]]
                """
            ),
            Note(
                relativePath: md(episode),
                content: """
                # \(episode)

                **Opening beat:** Establish the world in one strong panel.

                - Hook: something changes for [[\(cast)]]
                - Set piece at [[\(location)]]
                - Cliff: end on a question, not an answer
                """
            ),
            Note(
                relativePath: md(location),
                content: """
                # \(location)

                Atmosphere, layout, and recurring background details.

                Featured in [[\(episode)]] — tie scenes here to cast beats on [[\(cast)]].
                """
            ),
        ]

        let ids = PackCardIDs()
        let now = Date()
        let cards: [CanvasCard] = [
            labelCard(
                id: ids.label,
                text: "Episode board — drag cards, connect beats",
                x: 80,
                y: 40,
                createdAt: now.addingTimeInterval(-7200)
            ),
            linkedCard(
                id: ids.a,
                path: md(cast),
                title: cast,
                x: 80,
                y: 140,
                createdAt: now.addingTimeInterval(-5400)
            ),
            linkedCard(
                id: ids.b,
                path: md(episode),
                title: episode,
                x: 380,
                y: 140,
                createdAt: now.addingTimeInterval(-3600)
            ),
            linkedCard(
                id: ids.c,
                path: md(location),
                title: location,
                x: 680,
                y: 140,
                createdAt: now.addingTimeInterval(-1800)
            ),
        ]

        let edges: [CanvasEdge] = [
            CanvasEdge(
                fromID: ids.a,
                fromSide: .right,
                toID: ids.b,
                toSide: .left,
                direction: .unidirectional,
                label: "opens in",
                createdAt: now.addingTimeInterval(-2700)
            ),
            CanvasEdge(
                fromID: ids.b,
                fromSide: .right,
                toID: ids.c,
                toSide: .left,
                direction: .unidirectional,
                label: "set in",
                createdAt: now.addingTimeInterval(-900)
            ),
        ]

        return pack(
            worldName: worldName,
            notes: notes,
            cards: cards,
            edges: edges,
            transform: CanvasViewTransform(x: -40, y: -20, zoom: 0.95)
        )
    }

    // MARK: - Novelist (vertical story spine)

    private static func novelistPack(worldName: String) -> OnboardingStarterPack {
        let protagonist = "Protagonist"
        let incident = "Inciting Incident"
        let act = "Act I — Opening"
        let theme = "Central Theme"

        let notes: [Note] = [
            Note(
                relativePath: md(protagonist),
                content: """
                # \(protagonist)

                Who they are, what they want, and what they're afraid to lose.

                **Pulled into:** [[\(incident)]]
                **Echoes:** [[\(theme)]]
                """
            ),
            Note(
                relativePath: md(incident),
                content: """
                # \(incident)

                The event that breaks the status quo and forces a choice.

                **Features:** [[\(protagonist)]]
                **Leads to:** [[\(act)]]
                """
            ),
            Note(
                relativePath: md(act),
                content: """
                # \(act)

                First major movement — establish tone, stakes, and rhythm.

                Builds from [[\(incident)]] and sets up the spine toward [[\(theme)]].
                """
            ),
            Note(
                relativePath: md(theme),
                content: """
                # \(theme)

                The question your story keeps asking.

                Trace it through [[\(protagonist)]] and every beat in [[\(act)]].
                """
            ),
        ]

        let ids = PackCardIDs()
        let now = Date()
        let centerX: CGFloat = 200
        let cards: [CanvasCard] = [
            labelCard(
                id: ids.label,
                text: "Story spine — link character → conflict → chapter",
                x: centerX - 40,
                y: 30,
                createdAt: now.addingTimeInterval(-7200)
            ),
            linkedCard(id: ids.a, path: md(protagonist), title: protagonist, x: centerX, y: 120, createdAt: now.addingTimeInterval(-5400)),
            linkedCard(id: ids.b, path: md(incident), title: incident, x: centerX, y: 320, createdAt: now.addingTimeInterval(-3600)),
            linkedCard(id: ids.c, path: md(act), title: act, x: centerX, y: 520, createdAt: now.addingTimeInterval(-1800)),
            linkedCard(id: ids.d, path: md(theme), title: theme, x: centerX + 280, y: 320, createdAt: now.addingTimeInterval(-900)),
        ]

        let edges: [CanvasEdge] = [
            edge(ids.a, .bottom, ids.b, .top, label: "pulled into", at: now.addingTimeInterval(-4500)),
            edge(ids.b, .bottom, ids.c, .top, label: "leads to", at: now.addingTimeInterval(-2700)),
            edge(ids.b, .right, ids.d, .left, label: "echoes", at: now.addingTimeInterval(-1350)),
        ]

        return pack(
            worldName: worldName,
            notes: notes,
            cards: cards,
            edges: edges,
            transform: CanvasViewTransform(x: -60, y: -10, zoom: 0.9)
        )
    }

    // MARK: - Worldbuilder (hub and spokes)

    private static func worldbuilderPack(worldName: String) -> OnboardingStarterPack {
        hubPack(
            worldName: worldName,
            overviewTitle: "World Overview",
            overviewBody: """
            # World Overview

            Your canon hub for **\(worldName)** — link lore, places, and events from here.

            - [[Kingdom of Vale]]
            - [[The Sundering]]
            - [[Factions]]
            """,
            spokeNotes: [
                (
                    "Kingdom of Vale",
                    """
                    # Kingdom of Vale

                    Geography, culture, and power centers.

                    Central to [[World Overview]] — shaped by [[The Sundering]].
                    """
                ),
                (
                    "The Sundering",
                    """
                    # The Sundering

                    A defining historical event — who caused it, who survived, what's still unresolved.

                    Referenced in [[Kingdom of Vale]] and [[Factions]].
                    """
                ),
                (
                    "Factions",
                    """
                    # Factions

                    Alliances, rivalries, and hidden agendas.

                    See [[World Overview]] for the big picture; tensions trace back to [[The Sundering]].
                    """
                ),
            ],
            label: "World hub — connect regions, history, and factions"
        )
    }

    private static func campaignPack(worldName: String) -> OnboardingStarterPack {
        hubPack(
            worldName: worldName,
            overviewTitle: "Campaign Overview",
            overviewBody: """
            # Campaign Overview

            Session prep hub for **\(worldName)**.

            - [[Faction Map]]
            - [[Last Session]]
            - [[Next Hook]]
            """,
            spokeNotes: [
                (
                    "Faction Map",
                    """
                    # Faction Map

                    Who holds what, who wants what, and where lines are drawn.

                    Tie session events back to [[Campaign Overview]].
                    """
                ),
                (
                    "Last Session",
                    """
                    # Last Session

                    What happened, open threads, and player choices that matter.

                    Sets up [[Next Hook]] from [[Campaign Overview]].
                    """
                ),
                (
                    "Next Hook",
                    """
                    # Next Hook

                    The question or threat that pulls the party forward.

                    Builds on [[Last Session]] and [[Faction Map]] tensions.
                    """
                ),
            ],
            label: "Campaign board — factions, sessions, and hooks"
        )
    }

    private static func hubPack(
        worldName: String,
        overviewTitle: String,
        overviewBody: String,
        spokeNotes: [(String, String)],
        label: String
    ) -> OnboardingStarterPack {
        var notes: [Note] = [
            Note(relativePath: md(overviewTitle), content: overviewBody),
        ]
        for (title, body) in spokeNotes {
            notes.append(Note(relativePath: md(title), content: body))
        }

        let ids = PackCardIDs()
        let now = Date()
        let hubX: CGFloat = 340
        let hubY: CGFloat = 260

        var cards: [CanvasCard] = [
            labelCard(id: ids.label, text: label, x: hubX - 20, y: 60, createdAt: now.addingTimeInterval(-7200)),
            linkedCard(
                id: ids.a,
                path: md(overviewTitle),
                title: overviewTitle,
                x: hubX,
                y: hubY,
                width: 260,
                height: 180,
                createdAt: now.addingTimeInterval(-5400)
            ),
        ]

        let spokePositions: [(CGFloat, CGFloat)] = [
            (80, 120),
            (620, 120),
            (340, 520),
        ]

        var spokeIDs: [String] = []
        for (index, (title, _)) in spokeNotes.enumerated() {
            let spokeID = "spoke-\(index)"
            spokeIDs.append(spokeID)
            let pos = spokePositions[index]
            cards.append(
                linkedCard(
                    id: spokeID,
                    path: md(title),
                    title: title,
                    x: pos.0,
                    y: pos.1,
                    createdAt: now.addingTimeInterval(-Double(3600 - index * 900))
                )
            )
        }

        var edges: [CanvasEdge] = []
        for (index, spokeID) in spokeIDs.enumerated() {
            let side: (CanvasSide, CanvasSide) = switch index {
            case 0: (.left, .right)
            case 1: (.right, .left)
            default: (.bottom, .top)
            }
            edges.append(
                edge(
                    ids.a,
                    side.0,
                    spokeID,
                    side.1,
                    label: index == 2 ? "connects" : "links",
                    at: now.addingTimeInterval(-Double(1800 - index * 450))
                )
            )
        }

        return pack(
            worldName: worldName,
            notes: notes,
            cards: cards,
            edges: edges,
            transform: CanvasViewTransform(x: -80, y: -40, zoom: 0.85)
        )
    }

    // MARK: - Helpers

    private struct PackCardIDs {
        let label = UUID().uuidString
        let a = UUID().uuidString
        let b = UUID().uuidString
        let c = UUID().uuidString
        let d = UUID().uuidString
    }

    private static func md(_ title: String) -> String {
        "\(title).md"
    }

    private static func pack(
        worldName: String,
        notes: [Note],
        cards: [CanvasCard],
        edges: [CanvasEdge],
        transform: CanvasViewTransform
    ) -> OnboardingStarterPack {
        let sanitized = worldName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let canvasName = sanitized.isEmpty ? "World Map.canvas" : "\(sanitized).canvas"
        return OnboardingStarterPack(
            notes: notes,
            canvasRelativePath: canvasName,
            canvas: CanvasDocumentSnapshot(cards: cards, edges: edges, transform: transform)
        )
    }

    private static func linkedCard(
        id: String,
        path: String,
        title: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat = 240,
        height: CGFloat = 160,
        createdAt: Date
    ) -> CanvasCard {
        CanvasCard(
            id: id,
            kind: .note,
            x: x,
            y: y,
            width: width,
            height: height,
            content: path,
            title: title,
            createdAt: createdAt
        )
    }

    private static func labelCard(
        id: String,
        text: String,
        x: CGFloat,
        y: CGFloat,
        createdAt: Date
    ) -> CanvasCard {
        CanvasCard(
            id: id,
            kind: .text,
            x: x,
            y: y,
            width: 320,
            height: 48,
            content: text,
            createdAt: createdAt
        )
    }

    private static func edge(
        _ fromID: String,
        _ fromSide: CanvasSide,
        _ toID: String,
        _ toSide: CanvasSide,
        label: String,
        at createdAt: Date
    ) -> CanvasEdge {
        CanvasEdge(
            fromID: fromID,
            fromSide: fromSide,
            toID: toID,
            toSide: toSide,
            direction: .unidirectional,
            label: label,
            createdAt: createdAt
        )
    }
}
