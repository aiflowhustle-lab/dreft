import XCTest
@testable import Dreft
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

final class NoteImageEmbedRoundTripTests: XCTestCase {
    private let assetPath = ".dreft/assets/photo.jpg"

    func testSegmentsPreserveAlias() {
        let markdown = "![[photo.jpg|My caption]]"
        let segments = NoteCardEmbedSupport.segments(from: markdown, vaultURL: nil)
        XCTAssertEqual(segments.count, 1)
        guard case .image(let path, let alias) = segments[0] else {
            return XCTFail("Expected image segment")
        }
        XCTAssertEqual(path, assetPath)
        XCTAssertEqual(alias, "My caption")
    }

    func testEmbedMarkdownIncludesAlias() {
        let markdown = NoteCardEmbedSupport.embedMarkdown(path: assetPath, alias: "Caption")
        XCTAssertEqual(markdown, "![[\(assetPath)|Caption]]")
    }

    func testMarkdownPreservingEmbedsAllowsEmptyAfterDelete() {
        let previous = "![[\(assetPath)|Caption]]\nHello"
        let empty = NSAttributedString(string: "")
        let result = NoteImageEmbedAttributedSupport.markdownPreservingEmbeds(
            from: empty,
            previousMarkdown: previous,
            vaultURL: nil
        )
        XCTAssertEqual(result, "")
    }

    func testMarkdownPreservingEmbedsSerializesRemainingAttachments() {
        let previous = "![[\(assetPath)]]"
        let attachment = NoteImageTextAttachment(
            vaultPath: assetPath,
            alias: nil,
            cgImage: Self.singlePixelImage(),
            size: CGSize(width: 10, height: 10)
        )
        let attributed = NSMutableAttributedString(attachment: attachment)
        let result = NoteImageEmbedAttributedSupport.markdownPreservingEmbeds(
            from: attributed,
            previousMarkdown: previous,
            vaultURL: nil
        )
        XCTAssertEqual(result, "![[\(assetPath)]]")
    }

    func testMarkdownPreservingEmbedsFallsBackWhenSerializationFails() {
        let previous = "![[\(assetPath)|Caption]]"
        let attributed = NSAttributedString(string: "\u{FFFC}")
        let result = NoteImageEmbedAttributedSupport.markdownPreservingEmbeds(
            from: attributed,
            previousMarkdown: previous,
            vaultURL: nil
        )
        XCTAssertEqual(result, previous)
    }

    func testShouldRebuildDetectsDuplicateEmbeds() {
        let markdown = "![[\(assetPath)]]\n![[\(assetPath)]]"
        let singleAttachment = NSMutableAttributedString(
            attachment: NoteImageTextAttachment(
                vaultPath: assetPath,
                alias: nil,
                cgImage: Self.singlePixelImage(),
                size: CGSize(width: 10, height: 10)
            )
        )
        XCTAssertTrue(
            NoteImageEmbedAttributedSupport.shouldRebuildAttributedText(
                bindingMarkdown: markdown,
                currentAttributed: singleAttachment,
                vaultURL: nil
            )
        )
    }

    func testShouldRebuildDetectsAliasChange() {
        let markdown = "![[\(assetPath)|One]]"
        let attachment = NSMutableAttributedString(
            attachment: NoteImageTextAttachment(
                vaultPath: assetPath,
                alias: "Two",
                cgImage: Self.singlePixelImage(),
                size: CGSize(width: 10, height: 10)
            )
        )
        XCTAssertTrue(
            NoteImageEmbedAttributedSupport.shouldRebuildAttributedText(
                bindingMarkdown: markdown,
                currentAttributed: attachment,
                vaultURL: nil
            )
        )
    }

    func testMarkdownFromAttachmentPreservesAlias() {
        let attachment = NoteImageTextAttachment(
            vaultPath: assetPath,
            alias: "My caption",
            cgImage: Self.singlePixelImage(),
            size: CGSize(width: 10, height: 10)
        )
        let attributed = NSMutableAttributedString(attachment: attachment)
        let markdown = NoteImageEmbedAttributedSupport.markdown(from: attributed)
        XCTAssertEqual(markdown, "![[\(assetPath)|My caption]]")
    }

    func testTextEmbedRoundTripPreservesInlineSpacing() {
        let source = "Text![[\(assetPath)]]More"
        let segments = NoteCardEmbedSupport.segments(from: source, vaultURL: nil)
        XCTAssertEqual(segments.count, 3)
        guard case .text(let leading) = segments[0],
              case .image(let path, _) = segments[1],
              case .text(let trailing) = segments[2] else {
            return XCTFail("Unexpected segment layout")
        }
        XCTAssertEqual(leading, "Text")
        XCTAssertEqual(path, assetPath)
        XCTAssertEqual(trailing, "More")
    }

    func testSanitizeEmbedSpacingIsIdempotent() {
        let source = "Hello\n\n![[\(assetPath)]]\n\nWorld"
        let first = NoteCardEmbedEditingSupport.sanitizeEmbedSpacing(in: source, vaultURL: nil)
        let second = NoteCardEmbedEditingSupport.sanitizeEmbedSpacing(in: first, vaultURL: nil)
        XCTAssertEqual(first, second)
    }

    func testSanitizeEmbedSpacingPreservesCaretWithEmoji() {
        let source = "Hello 👋\n![[\(assetPath)]]\n"
        let cursor = (source as NSString).length
        let sanitized = NoteCardEmbedEditingSupport.sanitizeEmbedSpacing(
            in: source,
            vaultURL: nil,
            selectedRange: NSRange(location: cursor, length: 0)
        )
        XCTAssertNotNil(sanitized.selectedRange)
        XCTAssertLessThanOrEqual(
            (sanitized.selectedRange?.location ?? 0) + (sanitized.selectedRange?.length ?? 0),
            (sanitized.text as NSString).length
        )
    }

    private static func singlePixelImage() -> CGImage {
        var pixel: UInt32 = 0xFF_FF_FF_FF
        let provider = CGDataProvider(data: Data(bytes: &pixel, count: 4) as CFData)!
        return CGImage(
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }
}

// MARK: - Resizing images in notes

final class NoteImageResizeTests: XCTestCase {
    private let map = ".dreft/assets/map.png"
    private let face = ".dreft/assets/face.png"

    func testWidthIsReadFromTheEmbed() {
        XCTAssertEqual(NoteCardEmbedSupport.imageWidth(fromAlias: "300"), 300)
        XCTAssertEqual(NoteCardEmbedSupport.imageWidth(fromAlias: "300x200"), 300)
        XCTAssertEqual(NoteCardEmbedSupport.imageWidth(fromAlias: "A map|240"), 240)
        XCTAssertNil(NoteCardEmbedSupport.imageWidth(fromAlias: nil))
        XCTAssertNil(NoteCardEmbedSupport.imageWidth(fromAlias: "A map"))
        XCTAssertNil(NoteCardEmbedSupport.imageWidth(fromAlias: "0"))
        XCTAssertNil(NoteCardEmbedSupport.imageWidth(fromAlias: "3 cats"))
    }

    func testSettingAWidthOnlyChangesThatImage() {
        let note = "Intro\n![[\(map)]]\nmiddle ![[\(face)]] end\n![[\(map)]]\n"
        let resized = NoteCardEmbedSupport.settingImageWidth(
            320, forImagePath: map, occurrence: 1, in: note, vaultURL: nil
        )
        XCTAssertEqual(resized, "Intro\n![[\(map)]]\nmiddle ![[\(face)]] end\n![[\(map)|320]]\n")

        let other = NoteCardEmbedSupport.settingImageWidth(
            150, forImagePath: face, occurrence: 0, in: resized, vaultURL: nil
        )
        XCTAssertEqual(other, "Intro\n![[\(map)]]\nmiddle ![[\(face)|150]] end\n![[\(map)|320]]\n")
    }

    func testChangingAndRemovingAWidthKeepsTheCaption() {
        let note = "![[\(map)|Old map|200]]"
        let changed = NoteCardEmbedSupport.settingImageWidth(
            410, forImagePath: map, occurrence: 0, in: note, vaultURL: nil
        )
        XCTAssertEqual(changed, "![[\(map)|Old map|410]]")
        let removed = NoteCardEmbedSupport.settingImageWidth(
            nil, forImagePath: map, occurrence: 0, in: changed, vaultURL: nil
        )
        XCTAssertEqual(removed, "![[\(map)|Old map]]")
        XCTAssertEqual(
            NoteCardEmbedSupport.settingImageWidth(nil, forImagePath: map, occurrence: 0, in: "![[\(map)|90]]", vaultURL: nil),
            "![[\(map)]]"
        )
    }

    func testAMissingImageLeavesTheNoteUntouched() {
        let note = "Just text and ![[\(map)]]"
        XCTAssertEqual(
            NoteCardEmbedSupport.settingImageWidth(200, forImagePath: face, occurrence: 0, in: note, vaultURL: nil),
            note
        )
        XCTAssertEqual(
            NoteCardEmbedSupport.settingImageWidth(200, forImagePath: map, occurrence: 3, in: note, vaultURL: nil),
            note
        )
    }

    func testResizedNoteStillCountsItsImageAsInUse() {
        let paths = VaultFilesystem.noteAssetPaths(in: "![[\(map)|320]]", vaultURL: nil)
        XCTAssertTrue(paths.contains(map))
    }

    func testDisplaySizeKeepsProportionsAndStaysOnThePage() {
        let fitted = CGSize(width: 600, height: 300)
        XCTAssertEqual(NoteImageResizeMath.displaySize(fitted: fitted, chosenWidth: nil, maxWidth: 600), fitted)
        XCTAssertEqual(
            NoteImageResizeMath.displaySize(fitted: fitted, chosenWidth: 200, maxWidth: 600),
            CGSize(width: 200, height: 100)
        )
        // Wider than the page: capped at the page width.
        XCTAssertEqual(
            NoteImageResizeMath.displaySize(fitted: fitted, chosenWidth: 5000, maxWidth: 600),
            fitted
        )
        // Never smaller than the minimum.
        XCTAssertEqual(
            NoteImageResizeMath.displaySize(fitted: fitted, chosenWidth: 5, maxWidth: 600).width,
            NoteImageResizeMath.minimumWidth
        )
    }

    func testCaretAfterAResizeNeverSelectsTheLineBreak() {
        let note = "Intro\n![[\(map)|300]]\nAfter"
        let embed = try! XCTUnwrap(
            NoteCardEmbedSupport.imageEmbedRange(forImagePath: map, occurrence: 0, in: note, vaultURL: nil)
        )
        let caret = NoteImageResizeMath.caretIndex(afterImageAt: embed.location + embed.length - 1, in: note)
        XCTAssertEqual((note as NSString).substring(from: caret), "After")
        // Shown in the editor, that caret is a plain caret, not a selection.
        let shown = NoteImageEmbedAttributedSupport.attributedRange(
            fromMarkdownRange: NSRange(location: caret, length: 0), in: note, vaultURL: nil
        )
        XCTAssertEqual(shown.length, 0)

        // An image at the very end of the note: caret straight after it.
        let last = "![[\(map)]]"
        XCTAssertEqual(NoteImageResizeMath.caretIndex(afterImageAt: (last as NSString).length - 1, in: last), (last as NSString).length)
    }

    func testDraggingBackToFullWidthRemovesTheStoredWidth() {
        XCTAssertEqual(NoteImageResizeMath.storedWidth(forDraggedWidth: 250.4, maxWidth: 600), 250)
        XCTAssertNil(NoteImageResizeMath.storedWidth(forDraggedWidth: 598, maxWidth: 600))
        XCTAssertNil(NoteImageResizeMath.storedWidth(forDraggedWidth: 900, maxWidth: 600))
        XCTAssertEqual(NoteImageResizeMath.storedWidth(forDraggedWidth: 3, maxWidth: 600), 48)
    }
}

#if canImport(UIKit)
@MainActor
final class NoteImageResizeEditorTests: XCTestCase {
    /// Draws a real note with two copies of one picture and checks that the editor
    /// finds each picture where it is drawn, at the size the note asks for.
    func testEditorFindsImagesAtTheirDrawnSize() throws {
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("DreftResize-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200))
        let png = renderer.pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        }
        let path = try VaultFilesystem.saveCanvasImage(data: png, vaultURL: vault, suggestedName: "map")
        let note = "Before\n![[\(path)]]\nBetween\n![[\(path)|200]]\nAfter"

        let attributed = NoteImageEmbedAttributedSupport.attributedString(
            from: note,
            selectedRange: NSRange(location: 0, length: 0),
            fontSize: 16,
            editorBackground: .white,
            vaultURL: vault,
            imageEmbedMaxWidth: 500,
            hideTaskListMarkers: false,
            honorsImageWidths: true
        )

        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 520, height: CGFloat.greatestFiniteMagnitude))
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        let textView = NoteEditingUITextView(frame: CGRect(x: 0, y: 0, width: 540, height: 900), textContainer: container)
        textView.attributedText = attributed
        textView.layoutIfNeeded()

        let placements = NoteImageResizeGeometry.placements(
            in: textView.textStorage, layoutManager: textView.layoutManager, textContainer: textView.textContainer
        )
        XCTAssertEqual(placements.count, 2)
        XCTAssertEqual(placements.map(\.occurrence), [0, 1])
        XCTAssertEqual(placements[0].rect.width, 500, accuracy: 1)
        XCTAssertEqual(placements[0].rect.height, 250, accuracy: 1)
        XCTAssertEqual(placements[1].rect.width, 200, accuracy: 1)
        XCTAssertEqual(placements[1].rect.height, 100, accuracy: 1)
        // The second picture is drawn below the first, and neither overlaps the other.
        XCTAssertGreaterThan(placements[1].rect.minY, placements[0].rect.maxY)
        XCTAssertGreaterThanOrEqual(placements[0].rect.minY, 0)

        // Selecting the second picture puts the outline exactly on it.
        textView.imageResizeEnabled = true
        textView.reselectImageForResize(path: path, occurrence: 1)
        let overlay = try XCTUnwrap(textView.subviews.compactMap { $0 as? NoteImageResizeOverlayView }.first)
        XCTAssertEqual(overlay.frame.width, 200, accuracy: 1)
        XCTAssertEqual(
            overlay.frame.minY,
            placements[1].rect.minY + textView.textContainerInset.top,
            accuracy: 1
        )

        // Save a picture of the editor so the outline can be looked at.
        let snapshot = UIGraphicsImageRenderer(bounds: textView.bounds).image { _ in
            textView.drawHierarchy(in: textView.bounds, afterScreenUpdates: true)
        }
        if let out = ProcessInfo.processInfo.environment["DREFT_RESIZE_SNAPSHOT"], let data = snapshot.pngData() {
            try? data.write(to: URL(fileURLWithPath: out))
        }
    }
}
#endif
