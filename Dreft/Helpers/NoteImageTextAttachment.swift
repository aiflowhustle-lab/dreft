import CoreGraphics
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Inline canvas note image rendered by TextKit at exact bounds (no overlay guesswork).
final class NoteImageTextAttachment: NSTextAttachment {
    let vaultPath: String
    let alias: String?

    #if canImport(UIKit)
    init(vaultPath: String, alias: String? = nil, cgImage: CGImage, size: CGSize) {
        self.vaultPath = vaultPath
        self.alias = alias
        super.init(data: nil, ofType: nil)
        let scale = UIScreen.main.scale
        let rounded = NoteImageResizeMath.roundedImage(cgImage, pointSize: size, scale: scale) ?? cgImage
        image = UIImage(cgImage: rounded, scale: scale, orientation: .up)
        bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    }

    override func attachmentBounds(
        for textContainer: NSTextContainer?,
        proposedLineFragment lineFrag: CGRect,
        glyphPosition position: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        var rect = bounds
        guard rect.width > 0, rect.height > 0 else { return rect }

        if rect.width > lineFrag.width, lineFrag.width > 0 {
            let scale = rect.height / rect.width
            rect.size.width = lineFrag.width
            rect.size.height = lineFrag.width * scale
        }

        let font = UIFont.systemFont(ofSize: WikilinkEditorSupport.bodyFontSize)
        rect.origin.y = font.descender - rect.height * 0.02
        return rect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    #elseif canImport(AppKit)
    init(vaultPath: String, alias: String? = nil, cgImage: CGImage, size: CGSize) {
        self.vaultPath = vaultPath
        self.alias = alias
        super.init(data: nil, ofType: nil)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let rounded = NoteImageResizeMath.roundedImage(cgImage, pointSize: size, scale: scale) ?? cgImage
        image = NSImage(cgImage: rounded, size: NSSize(width: size.width, height: size.height))
        bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    #endif
}

enum NoteImageEmbedAttributedSupport {
    static func usesInlineAttachments(
        hideResolvedImageEmbeds: Bool,
        vaultURL: URL?,
        imageEmbedMaxWidth: CGFloat?
    ) -> Bool {
        hideResolvedImageEmbeds && vaultURL != nil && imageEmbedMaxWidth != nil
    }

    static func attributedString(
        from markdown: String,
        selectedRange: NSRange,
        fontSize: CGFloat,
        editorBackground: Color,
        vaultURL: URL?,
        imageEmbedMaxWidth: CGFloat,
        hideTaskListMarkers: Bool,
        honorsImageWidths: Bool = false
    ) -> NSAttributedString {
        let segments = NoteCardEmbedSupport.segments(from: markdown, vaultURL: vaultURL)
        let result = NSMutableAttributedString()

        for segment in segments {
            switch segment {
            case .text(let text):
                guard !text.isEmpty else { continue }
                let styled = WikilinkEditorSupport.attributedString(
                    for: text,
                    selectedRange: NSRange(location: NSNotFound, length: 0),
                    fontSize: fontSize,
                    hiddenDelimiterOn: editorBackground,
                    vaultURL: vaultURL,
                    hideResolvedImageEmbeds: false,
                    imageEmbedMaxWidth: imageEmbedMaxWidth,
                    hideTaskListMarkers: hideTaskListMarkers
                )
                result.append(styled)
            case .image(let path, let alias):
                appendImageAttachment(
                    path: path,
                    alias: alias,
                    to: result,
                    fontSize: fontSize,
                    vaultURL: vaultURL,
                    imageEmbedMaxWidth: imageEmbedMaxWidth,
                    honorsImageWidths: honorsImageWidths
                )
            }
        }

        if result.length == 0 {
            return WikilinkEditorSupport.attributedString(
                for: markdown,
                selectedRange: selectedRange,
                fontSize: fontSize,
                hiddenDelimiterOn: editorBackground,
                vaultURL: vaultURL,
                hideTaskListMarkers: hideTaskListMarkers
            )
        }

        return result
    }

    static func markdown(from attributed: NSAttributedString, fallbackMarkdown: String? = nil, vaultURL: URL? = nil) -> String {
        let ns = attributed.string as NSString
        guard ns.length > 0 else { return "" }

        var markdown = ""
        markdown.reserveCapacity(ns.length)

        var fallbackEmbedIndex = 0
        let fallbackEmbeds = fallbackMarkdown.flatMap {
            NoteCardEmbedSupport.imageEmbedRanges(in: $0, vaultURL: vaultURL)
        } ?? []

        var index = 0
        while index < ns.length {
            let char = ns.substring(with: NSRange(location: index, length: 1))

            if char == "\u{FFFC}" {
                if let attachment = attributed.attribute(
                    .attachment,
                    at: index,
                    effectiveRange: nil
                ) as? NoteImageTextAttachment {
                    markdown += NoteCardEmbedSupport.embedMarkdown(path: attachment.vaultPath, alias: attachment.alias)
                } else if fallbackEmbedIndex < fallbackEmbeds.count, let fallbackMarkdown {
                    let embed = fallbackEmbeds[fallbackEmbedIndex]
                    markdown += (fallbackMarkdown as NSString).substring(with: embed)
                    fallbackEmbedIndex += 1
                }
                index += 1
                continue
            }

            if let attachment = attributed.attribute(
                .attachment,
                at: index,
                effectiveRange: nil
            ) as? NoteImageTextAttachment {
                markdown += NoteCardEmbedSupport.embedMarkdown(path: attachment.vaultPath, alias: attachment.alias)
                index += 1
                continue
            }

            markdown += char
            index += 1
        }

        return markdown
    }

    static func embedPaths(from attributed: NSAttributedString) -> [String] {
        var paths: [String] = []
        let ns = attributed.string as NSString
        var index = 0
        while index < ns.length {
            if let attachment = attributed.attribute(
                .attachment,
                at: index,
                effectiveRange: nil
            ) as? NoteImageTextAttachment {
                paths.append(attachment.vaultPath)
                index += 1
                continue
            }
            index += 1
        }
        return paths
    }

    static func embedSignatures(from attributed: NSAttributedString) -> [String] {
        var signatures: [String] = []
        let ns = attributed.string as NSString
        var index = 0
        while index < ns.length {
            if let attachment = attributed.attribute(
                .attachment,
                at: index,
                effectiveRange: nil
            ) as? NoteImageTextAttachment {
                if let alias = attachment.alias, !alias.isEmpty {
                    signatures.append("\(attachment.vaultPath)|\(alias)")
                } else {
                    signatures.append(attachment.vaultPath)
                }
                index += 1
                continue
            }
            index += 1
        }
        return signatures
    }

    static func markdownPreservingEmbeds(
        from attributed: NSAttributedString,
        previousMarkdown: String,
        vaultURL: URL?
    ) -> String {
        let extracted = markdown(
            from: attributed,
            fallbackMarkdown: previousMarkdown,
            vaultURL: vaultURL
        )
        let previousPaths = NoteCardEmbedSupport.imagePaths(from: previousMarkdown, vaultURL: vaultURL)
        let extractedPaths = NoteCardEmbedSupport.imagePaths(from: extracted, vaultURL: vaultURL)
        let attributedPaths = embedPaths(from: attributed)
        if !previousPaths.isEmpty, extractedPaths.isEmpty, !attributedPaths.isEmpty {
            return previousMarkdown
        }
        return extracted
    }

    /// Character indices occupied by inline image attachments — must not be restyled in place.
    static func inlineImageAttachmentRanges(in attributed: NSAttributedString) -> [NSRange] {
        guard attributed.length > 0 else { return [] }
        var ranges: [NSRange] = []
        let ns = attributed.string as NSString
        var index = 0
        while index < ns.length {
            if attributed.attribute(.attachment, at: index, effectiveRange: nil) is NoteImageTextAttachment {
                ranges.append(NSRange(location: index, length: 1))
                index += 1
            } else {
                index += 1
            }
        }
        return ranges
    }

    static func textRangesExcludingInlineImageAttachments(in attributed: NSAttributedString) -> [NSRange] {
        let protected = inlineImageAttachmentRanges(in: attributed)
        guard !protected.isEmpty else {
            return [NSRange(location: 0, length: attributed.length)]
        }

        var ranges: [NSRange] = []
        var cursor = 0
        for attachment in protected {
            if attachment.location > cursor {
                ranges.append(NSRange(location: cursor, length: attachment.location - cursor))
            }
            cursor = max(cursor, attachment.location + attachment.length)
        }
        if cursor < attributed.length {
            ranges.append(NSRange(location: cursor, length: attributed.length - cursor))
        }
        return ranges
    }

    static func shouldRebuildAttributedText(
        bindingMarkdown: String,
        currentAttributed: NSAttributedString,
        vaultURL: URL?
    ) -> Bool {
        let bindingSignatures = NoteCardEmbedSupport.embedSignatures(from: bindingMarkdown, vaultURL: vaultURL)
        let viewSignatures = embedSignatures(from: currentAttributed)
        if viewSignatures.isEmpty, !bindingSignatures.isEmpty {
            return true
        }
        if !bindingSignatures.isEmpty, viewSignatures.isEmpty {
            return true
        }
        return bindingSignatures != viewSignatures
    }

    static func attributedRange(fromMarkdownRange markdownRange: NSRange, in markdown: String, vaultURL: URL?) -> NSRange {
        guard markdownRange.location != NSNotFound else {
            return NSRange(location: NSNotFound, length: 0)
        }

        let ns = markdown as NSString
        let clamped = clamp(markdownRange, in: ns.length)
        var attributedLocation = 0
        var markdownCursor = 0
        var selectionStart = -1
        var selectionEnd = -1
        let targetStart = clamped.location
        let targetEnd = clamped.location + clamped.length

        while markdownCursor <= ns.length {
            if markdownCursor == ns.length {
                if selectionStart < 0, targetStart <= markdownCursor {
                    selectionStart = attributedLocation
                }
                if selectionEnd < 0, targetEnd <= markdownCursor {
                    selectionEnd = attributedLocation
                }
                break
            }

            if selectionStart < 0, markdownCursor >= targetStart {
                selectionStart = attributedLocation
            }

            if let embed = embedStarting(at: markdownCursor, in: markdown, vaultURL: vaultURL) {
                if markdownCursor >= targetEnd, selectionEnd < 0 {
                    selectionEnd = attributedLocation
                }

                markdownCursor = embed.location + embed.length
                attributedLocation += 1

                if markdownCursor < ns.length,
                   ns.substring(with: NSRange(location: markdownCursor, length: 1)) == "\n" {
                    if markdownCursor >= targetStart, selectionStart < 0 {
                        selectionStart = attributedLocation
                    }
                    if markdownCursor >= targetEnd, selectionEnd < 0 {
                        selectionEnd = attributedLocation + 1
                    }
                    markdownCursor += 1
                    attributedLocation += 1
                }
                continue
            }

            if markdownCursor >= targetEnd, selectionEnd < 0 {
                selectionEnd = attributedLocation
            }

            markdownCursor += 1
            attributedLocation += 1
        }

        if selectionStart < 0 { selectionStart = attributedLocation }
        if selectionEnd < 0 { selectionEnd = attributedLocation }

        return NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart))
    }

    static func markdownRange(fromAttributedRange attributedRange: NSRange, in markdown: String, vaultURL: URL?) -> NSRange {
        guard attributedRange.location != NSNotFound else {
            return NSRange(location: NSNotFound, length: 0)
        }

        let ns = markdown as NSString
        var markdownCursor = 0
        var attributedCursor = 0
        var selectionStart = -1
        var selectionEnd = -1
        let targetStart = attributedRange.location
        let targetEnd = attributedRange.location + attributedRange.length

        while markdownCursor <= ns.length {
            if markdownCursor == ns.length {
                if selectionStart < 0, targetStart <= attributedCursor {
                    selectionStart = markdownCursor
                }
                if selectionEnd < 0, targetEnd <= attributedCursor {
                    selectionEnd = markdownCursor
                }
                break
            }

            if selectionStart < 0, attributedCursor >= targetStart {
                selectionStart = markdownCursor
            }

            if let embed = embedStarting(at: markdownCursor, in: markdown, vaultURL: vaultURL) {
                if attributedCursor >= targetEnd, selectionEnd < 0 {
                    selectionEnd = markdownCursor + embed.length
                }

                markdownCursor = embed.location + embed.length
                attributedCursor += 1

                if markdownCursor < ns.length,
                   ns.substring(with: NSRange(location: markdownCursor, length: 1)) == "\n" {
                    if attributedCursor >= targetStart, selectionStart < 0 {
                        selectionStart = markdownCursor
                    }
                    if attributedCursor >= targetEnd, selectionEnd < 0 {
                        selectionEnd = markdownCursor + 1
                    }
                    markdownCursor += 1
                    attributedCursor += 1
                }
                continue
            }

            if attributedCursor >= targetEnd, selectionEnd < 0 {
                selectionEnd = markdownCursor
            }

            markdownCursor += 1
            attributedCursor += 1
        }

        if selectionStart < 0 { selectionStart = markdownCursor }
        if selectionEnd < 0 { selectionEnd = markdownCursor }

        return clamp(NSRange(location: selectionStart, length: selectionEnd - selectionStart), in: ns.length)
    }

    private static func appendImageAttachment(
        path: String,
        alias: String?,
        to result: NSMutableAttributedString,
        fontSize: CGFloat,
        vaultURL: URL?,
        imageEmbedMaxWidth: CGFloat,
        honorsImageWidths: Bool
    ) {
        let fittedSize = NoteCardInlineImageMetrics.blockAttachmentSize(
            for: path,
            vaultURL: vaultURL,
            maxWidth: imageEmbedMaxWidth
        )
        // A width the person chose (stored as `![[image.png|300]]`) wins over "fit the page".
        let chosenWidth = honorsImageWidths ? NoteCardEmbedSupport.imageWidth(fromAlias: alias) : nil
        let blockSize = NoteImageResizeMath.displaySize(
            fitted: fittedSize,
            chosenWidth: chosenWidth,
            maxWidth: imageEmbedMaxWidth
        )
        let cacheID = "note-embed|\(path)"
        let cgImage = CanvasImageCache.shared.cachedImage(forCardID: cacheID, content: path)
            ?? CanvasImageCache.shared.displayImage(forCardID: cacheID, content: path, vaultURL: vaultURL)
        if let cgImage {
            let attachment = NoteImageTextAttachment(
                vaultPath: path,
                alias: alias,
                cgImage: cgImage,
                size: blockSize
            )
            let attachmentString = NSMutableAttributedString(attachment: attachment)
            attachmentString.addAttributes(
                blockParagraphAttributes(fontSize: fontSize),
                range: NSRange(location: 0, length: attachmentString.length)
            )
            result.append(attachmentString)
            if chosenWidth == nil {
                NoteCardInlineImageMetrics.recordDisplaySize(blockSize, path: path, maxWidth: imageEmbedMaxWidth)
            }
        } else {
            result.append(
                NSAttributedString(
                    string: NoteCardEmbedSupport.embedMarkdown(path: path, alias: alias),
                    attributes: baseAttributes(fontSize: fontSize)
                )
            )
        }
    }

    private static func blockParagraphAttributes(fontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = 8
        style.paragraphSpacing = 8
        style.lineBreakMode = .byWordWrapping
        return baseAttributes(fontSize: fontSize).merging([.paragraphStyle: style]) { _, new in new }
    }

    private static func embedStarting(at location: Int, in markdown: String, vaultURL: URL?) -> NSRange? {
        NoteCardEmbedSupport.imageEmbedRanges(in: markdown, vaultURL: vaultURL)
            .first { $0.location == location }
    }

    private static func clamp(_ range: NSRange, in length: Int) -> NSRange {
        let location = min(max(range.location, 0), length)
        let end = min(max(range.location + range.length, location), length)
        return NSRange(location: location, length: end - location)
    }

    private static func baseAttributes(fontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        #if canImport(UIKit)
        return [.font: UIFont.systemFont(ofSize: fontSize)]
        #else
        return [.font: NSFont.systemFont(ofSize: fontSize)]
        #endif
    }
}


// MARK: - Resizing images inside a note

enum NoteImageResizeMath {
    static let minimumWidth: CGFloat = 48

    /// The size an image is drawn at: the fitted size, or the person's chosen width
    /// (never wider than the page, never tiny), keeping the picture's proportions.
    static func displaySize(fitted: CGSize, chosenWidth: CGFloat?, maxWidth: CGFloat) -> CGSize {
        guard let chosenWidth, fitted.width > 0, fitted.height > 0 else { return fitted }
        let width = clampedWidth(chosenWidth, maxWidth: maxWidth)
        return CGSize(width: width, height: (fitted.height * width / fitted.width).rounded())
    }

    static func clampedWidth(_ width: CGFloat, maxWidth: CGFloat) -> CGFloat {
        let upper = max(minimumWidth, maxWidth)
        return min(max(width, minimumWidth), upper)
    }

    /// Corner rounding for images in notes, in points.
    static let cornerRadius: CGFloat = 8

    /// Quick sizes offered on the selected image, as a share of the page width.
    /// `nil` means "fit the page".
    static let presetShares: [(title: String, share: CGFloat?)] = [
        ("S", 0.25), ("M", 0.5), ("L", 0.75), ("Fit", nil),
    ]

    static func presetWidth(share: CGFloat?, maxWidth: CGFloat) -> Int? {
        guard let share else { return nil }
        return storedWidth(forDraggedWidth: (maxWidth * share).rounded(), maxWidth: maxWidth)
    }

    /// The picture redrawn at its display size with softly rounded corners.
    static func roundedImage(_ image: CGImage, pointSize: CGSize, scale: CGFloat) -> CGImage? {
        let width = Int((pointSize.width * scale).rounded())
        let height = Int((pointSize.height * scale).rounded())
        guard width > 0, height > 0, width <= 8192, height <= 8192,
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let radius = min(cornerRadius * scale, CGFloat(min(width, height)) / 2)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        return context.makeImage()
    }

    /// Where to put the caret after selecting the image whose last character is at `index`:
    /// at the start of the next line when the image is followed by a line break,
    /// otherwise straight after the image.
    static func caretIndex(afterImageAt index: Int, in text: String) -> Int {
        let ns = text as NSString
        let after = min(max(index + 1, 0), ns.length)
        if after < ns.length, ns.substring(with: NSRange(location: after, length: 1)) == "\n" {
            return after + 1
        }
        return after
    }

    /// What to store after a drag: whole points, or `nil` when the image was dragged back
    /// to (almost) the full page width, so it keeps fitting the page on any screen.
    static func storedWidth(forDraggedWidth width: CGFloat, maxWidth: CGFloat) -> Int? {
        let clamped = clampedWidth(width, maxWidth: maxWidth)
        if clamped >= maxWidth - 4 { return nil }
        return Int(clamped.rounded())
    }
}

/// One image shown in the note editor, and where it is drawn.
struct NoteImageAttachmentPlacement {
    let characterIndex: Int
    let path: String
    /// 0 for the first time this image appears in the note, 1 for the second, and so on.
    let occurrence: Int
    /// In the text container's coordinates.
    let rect: CGRect
}

enum NoteImageResizeGeometry {
    static func placements(
        in storage: NSAttributedString,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer
    ) -> [NoteImageAttachmentPlacement] {
        guard storage.length > 0 else { return [] }
        var result: [NoteImageAttachmentPlacement] = []
        var seen: [String: Int] = [:]
        layoutManager.ensureLayout(for: textContainer)
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let attachment = value as? NoteImageTextAttachment else { return }
            let occurrence = seen[attachment.vaultPath, default: 0]
            seen[attachment.vaultPath] = occurrence + 1

            let glyphIndex = layoutManager.glyphIndexForCharacter(at: range.location)
            guard glyphIndex < layoutManager.numberOfGlyphs else { return }
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let location = layoutManager.location(forGlyphAt: glyphIndex)
            let bounds = attachment.attachmentBounds(
                for: textContainer,
                proposedLineFragment: lineRect,
                glyphPosition: location,
                characterIndex: range.location
            )
            guard bounds.width > 0, bounds.height > 0 else { return }
            // Text views are flipped, and the glyph location already includes the image's
            // own vertical offset, so it marks the image's bottom edge.
            let top = lineRect.minY + location.y - bounds.height
            result.append(NoteImageAttachmentPlacement(
                characterIndex: range.location,
                path: attachment.vaultPath,
                occurrence: occurrence,
                rect: CGRect(x: lineRect.minX + location.x, y: top, width: bounds.width, height: bounds.height)
            ))
        }
        return result
    }
}

#if canImport(UIKit)
/// The outline, corner handles and small size bar shown over a selected image in a note.
/// There is a handle on every corner so one is always on screen, even for a tall image.
final class NoteImageResizeOverlayView: UIView {
    static let handleSize: CGFloat = 18
    static let handleHitSize: CGFloat = 44
    /// Top-left, top-right, bottom-left, bottom-right.
    let handles: [UIView] = (0..<4).map { _ in UIView() }
    /// The size bar: Small, Medium, Large, Fit.
    let sizeBar = UIStackView()
    private(set) var sizeButtons: [UIButton] = []
    private let sizeLabel = UILabel()

    /// Dragging a right-hand handle to the right makes the image wider; a left-hand one, narrower.
    static func widthDirection(forHandleAt index: Int) -> CGFloat {
        index % 2 == 1 ? 1 : -1
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stroke = UIColor(AppColors.selectionStroke)
        backgroundColor = .clear
        layer.borderColor = stroke.cgColor
        layer.borderWidth = 1.5
        layer.cornerRadius = NoteImageResizeMath.cornerRadius
        for (index, handle) in handles.enumerated() {
            handle.tag = index
            handle.backgroundColor = .white
            handle.layer.borderColor = UIColor(AppColors.resizeCornerHandle).cgColor
            handle.layer.borderWidth = 2
            handle.layer.cornerRadius = Self.handleSize / 2
            handle.layer.shadowColor = UIColor.black.cgColor
            handle.layer.shadowOpacity = 0.18
            handle.layer.shadowRadius = 2
            handle.layer.shadowOffset = CGSize(width: 0, height: 1)
            handle.isAccessibilityElement = true
            handle.accessibilityLabel = "Resize image"
            handle.accessibilityHint = "Drag to make the image bigger or smaller"
            addSubview(handle)
        }

        sizeBar.axis = .horizontal
        sizeBar.spacing = 2
        sizeBar.isLayoutMarginsRelativeArrangement = true
        sizeBar.layoutMargins = UIEdgeInsets(top: 3, left: 4, bottom: 3, right: 4)
        sizeBar.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.96)
        sizeBar.layer.cornerRadius = 9
        sizeBar.layer.shadowColor = UIColor.black.cgColor
        sizeBar.layer.shadowOpacity = 0.16
        sizeBar.layer.shadowRadius = 6
        sizeBar.layer.shadowOffset = CGSize(width: 0, height: 2)
        for (index, preset) in NoteImageResizeMath.presetShares.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.setTitle(preset.title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            button.tintColor = UIColor(AppColors.resizeCornerHandle)
            button.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
            button.accessibilityLabel = ["Small", "Medium", "Large", "Fit to page"][min(index, 3)]
            sizeButtons.append(button)
            sizeBar.addArrangedSubview(button)
        }
        addSubview(sizeBar)

        sizeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        sizeLabel.textColor = .white
        sizeLabel.backgroundColor = UIColor(AppColors.resizeCornerHandle)
        sizeLabel.textAlignment = .center
        sizeLabel.layer.cornerRadius = 7
        sizeLabel.layer.masksToBounds = true
        sizeLabel.isHidden = true
        addSubview(sizeLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// While dragging: shows the width instead of the size bar.
    func setDragging(_ dragging: Bool) {
        sizeBar.isHidden = dragging
        sizeLabel.isHidden = !dragging
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = Self.handleSize
        // Each handle is centred on its corner.
        let centers = [
            CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.minX, y: bounds.maxY), CGPoint(x: bounds.maxX, y: bounds.maxY),
        ]
        for (handle, center) in zip(handles, centers) {
            handle.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            handle.center = center
        }

        let barSize = sizeBar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        // Top-right inside the image; on a narrow image it starts at the left edge instead.
        let inset: CGFloat = 12
        let barX = bounds.width >= barSize.width + inset * 2 ? bounds.maxX - barSize.width - inset : bounds.minX + inset
        sizeBar.frame = CGRect(x: barX, y: bounds.minY + inset, width: barSize.width, height: barSize.height)

        sizeLabel.text = "\(Int(bounds.width.rounded()))"
        let labelWidth = max(44, sizeLabel.intrinsicContentSize.width + 16)
        sizeLabel.frame = CGRect(x: bounds.midX - labelWidth / 2, y: bounds.midY - 12, width: labelWidth, height: 24)
    }

    /// Only the handles and the size bar take touches; everything else falls through to the text.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01 else { return nil }
        let hit = Self.handleHitSize
        if let handle = handles.first(where: { handle in
            CGRect(x: handle.center.x - hit / 2, y: handle.center.y - hit / 2, width: hit, height: hit).contains(point)
        }) {
            return handle
        }
        if !sizeBar.isHidden, sizeBar.frame.contains(point) {
            let inBar = convert(point, to: sizeBar)
            return sizeButtons.first { $0.frame.insetBy(dx: -1, dy: -6).contains(inBar) } ?? sizeBar
        }
        return nil
    }
}

final class NoteImageResizeGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
#elseif canImport(AppKit)
/// The outline, corner handles and small size bar shown over a selected image in a note.
/// There is a handle on every corner so one is always on screen, even for a tall image.
final class NoteImageResizeOverlayView: NSView {
    static let handleSize: CGFloat = 12
    private let handleLayers: [CALayer] = (0..<4).map { _ in CALayer() }
    private let barLayer = CALayer()
    private let barTextLayers: [CATextLayer] = NoteImageResizeMath.presetShares.map { _ in CATextLayer() }
    private let sizeLabelLayer = CATextLayer()
    private var isDragging = false

    private static let barButtonWidth: CGFloat = 34
    private static let barHeight: CGFloat = 26
    private static let barPadding: CGFloat = 4

    override var isFlipped: Bool { true }

    /// Dragging a right-hand handle to the right makes the image wider; a left-hand one, narrower.
    static func widthDirection(forHandleAt index: Int) -> CGFloat {
        index % 2 == 1 ? 1 : -1
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let handleColor = NSColor(AppColors.resizeCornerHandle)
        layer?.borderColor = NSColor(AppColors.selectionStroke).cgColor
        layer?.borderWidth = 1.5
        layer?.cornerRadius = NoteImageResizeMath.cornerRadius
        layer?.masksToBounds = false

        barLayer.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.96).cgColor
        barLayer.cornerRadius = 8
        barLayer.shadowColor = NSColor.black.cgColor
        barLayer.shadowOpacity = 0.18
        barLayer.shadowRadius = 5
        barLayer.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(barLayer)
        for (textLayer, preset) in zip(barTextLayers, NoteImageResizeMath.presetShares) {
            textLayer.string = preset.title
            textLayer.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
            textLayer.fontSize = 12
            textLayer.alignmentMode = .center
            textLayer.foregroundColor = handleColor.cgColor
            textLayer.contentsScale = scale
            barLayer.addSublayer(textLayer)
        }

        sizeLabelLayer.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        sizeLabelLayer.fontSize = 12
        sizeLabelLayer.alignmentMode = .center
        sizeLabelLayer.foregroundColor = NSColor.white.cgColor
        sizeLabelLayer.backgroundColor = handleColor.cgColor
        sizeLabelLayer.cornerRadius = 7
        sizeLabelLayer.contentsScale = scale
        sizeLabelLayer.isHidden = true
        layer?.addSublayer(sizeLabelLayer)

        for handleLayer in handleLayers {
            handleLayer.backgroundColor = NSColor.white.cgColor
            handleLayer.borderColor = handleColor.cgColor
            handleLayer.borderWidth = 2
            handleLayer.cornerRadius = Self.handleSize / 2
            layer?.addSublayer(handleLayer)
        }
        setAccessibilityLabel("Selected image. Drag a corner to resize, or pick a size.")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Top-left, top-right, bottom-left, bottom-right, in this view's own coordinates.
    var handleRects: [CGRect] {
        let size = Self.handleSize
        return [
            CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.minX, y: bounds.maxY), CGPoint(x: bounds.maxX, y: bounds.maxY),
        ].map { CGRect(x: $0.x - size / 2, y: $0.y - size / 2, width: size, height: size) }
    }

    /// The size bar (Small, Medium, Large, Fit), in this view's own coordinates.
    var sizeBarRect: CGRect {
        let width = Self.barButtonWidth * CGFloat(barTextLayers.count) + Self.barPadding * 2
        let inset: CGFloat = 10
        let x = bounds.width >= width + inset * 2 ? bounds.maxX - width - inset : bounds.minX + inset
        return CGRect(x: x, y: bounds.minY + inset, width: width, height: Self.barHeight)
    }

    /// Which size button is at `point` (this view's coordinates), if any.
    func sizeButtonIndex(at point: CGPoint) -> Int? {
        guard !isDragging, sizeBarRect.contains(point) else { return nil }
        let index = Int((point.x - sizeBarRect.minX - Self.barPadding) / Self.barButtonWidth)
        return min(max(index, 0), barTextLayers.count - 1)
    }

    /// While dragging: shows the width instead of the size bar.
    func setDragging(_ dragging: Bool) {
        isDragging = dragging
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (handleLayer, rect) in zip(handleLayers, handleRects) {
            handleLayer.frame = rect
        }
        barLayer.isHidden = isDragging
        barLayer.frame = sizeBarRect
        for (index, textLayer) in barTextLayers.enumerated() {
            textLayer.frame = CGRect(
                x: Self.barPadding + CGFloat(index) * Self.barButtonWidth,
                y: (Self.barHeight - 16) / 2,
                width: Self.barButtonWidth,
                height: 16
            )
        }
        sizeLabelLayer.isHidden = !isDragging
        sizeLabelLayer.string = "\(Int(bounds.width.rounded()))"
        sizeLabelLayer.frame = CGRect(x: bounds.midX - 26, y: bounds.midY - 9, width: 52, height: 18)
        CATransaction.commit()
    }

    /// Clicks are handled by the text view, so this view never takes the mouse.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
#endif
