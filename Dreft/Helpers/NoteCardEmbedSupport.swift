import Foundation

enum NoteCardContentSegment: Equatable {
    case text(String)
    case image(vaultPath: String, alias: String? = nil)
}

enum NoteCardEmbedSupport {
    /// Obsidian-style embeds (`![[file.jpg]]`) and image wikilinks (`[[file.jpg]]`).
    private static let embedPattern = #"!?\[\[([^\]|]+)(?:\|([^\]]*))?\]\]"#

    static func segments(from content: String, vaultURL: URL?) -> [NoteCardContentSegment] {
        guard let regex = try? NSRegularExpression(pattern: embedPattern) else {
            return content.isEmpty ? [] : [.text(content)]
        }

        let ns = content as NSString
        var segments: [NoteCardContentSegment] = []
        var cursor = 0
        let matches = regex.matches(in: content, range: NSRange(location: 0, length: ns.length))

        for match in matches {
            guard match.numberOfRanges > 1 else { continue }
            let range = match.range
            if range.location > cursor {
                appendText(ns.substring(with: NSRange(location: cursor, length: range.location - cursor)), to: &segments)
            }

            let target = ns.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if VaultFilesystem.isImageEmbedTarget(target) {
                let path = VaultFilesystem.preferredCanvasAssetPath(for: target)
                var alias: String?
                if match.numberOfRanges > 2, match.range(at: 2).location != NSNotFound {
                    let rawAlias = ns.substring(with: match.range(at: 2))
                    alias = rawAlias.isEmpty ? nil : rawAlias
                }
                segments.append(.image(vaultPath: path, alias: alias))
            } else {
                appendText(ns.substring(with: range), to: &segments)
            }

            cursor = range.location + range.length
        }

        if cursor < ns.length {
            appendText(ns.substring(from: cursor), to: &segments)
        }

        return segments
    }

    static func imagePaths(from content: String, vaultURL: URL?) -> [String] {
        segments(from: content, vaultURL: vaultURL).compactMap { segment in
            if case .image(let vaultPath, _) = segment { return vaultPath }
            return nil
        }
    }

    // MARK: - Image width (Obsidian style: `![[map.png|300]]`)

    /// The display width stored after the image name, if any. `300` and `300x200` both give 300.
    static func imageWidth(fromAlias alias: String?) -> CGFloat? {
        guard let last = alias?.split(separator: "|", omittingEmptySubsequences: false).last else { return nil }
        let trimmed = last.trimmingCharacters(in: .whitespaces)
        guard let widthPart = trimmed.split(separator: "x", omittingEmptySubsequences: false).first,
              !widthPart.isEmpty, widthPart.count <= 5,
              widthPart.allSatisfy({ $0.isASCII && $0.isNumber }),
              trimmed.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "x" }),
              let width = Int(widthPart), width > 0 else { return nil }
        return CGFloat(width)
    }

    /// Where the `occurrence`-th embed of the image at `path` sits in the note's text.
    static func imageEmbedRange(
        forImagePath path: String,
        occurrence: Int,
        in content: String,
        vaultURL: URL?
    ) -> NSRange? {
        let ns = content as NSString
        var seen = 0
        for range in imageEmbedRanges(in: content, vaultURL: vaultURL) {
            guard let target = embedParts(ns.substring(with: range))?.target,
                  VaultFilesystem.preferredCanvasAssetPath(for: target) == path else { continue }
            if seen == occurrence { return range }
            seen += 1
        }
        return nil
    }

    /// Returns the note's text with that image's width set to `width` points
    /// (`nil` removes the width, so the image fits the page again). Any caption is kept.
    static func settingImageWidth(
        _ width: Int?,
        forImagePath path: String,
        occurrence: Int,
        in content: String,
        vaultURL: URL?
    ) -> String {
        guard let range = imageEmbedRange(forImagePath: path, occurrence: occurrence, in: content, vaultURL: vaultURL)
        else { return content }
        let ns = content as NSString
        guard let parts = embedParts(ns.substring(with: range)) else { return content }
        var extras = parts.extras.filter { imageWidth(fromAlias: $0) == nil }
        if let width, width > 0 {
            extras.append(String(width))
        }
        let rebuilt = (parts.hasBang ? "![[" : "[[") + ([parts.target] + extras).joined(separator: "|") + "]]"
        return ns.replacingCharacters(in: range, with: rebuilt)
    }

    private static func embedParts(_ raw: String) -> (hasBang: Bool, target: String, extras: [String])? {
        let hasBang = raw.hasPrefix("!")
        let prefixLength = hasBang ? 3 : 2
        guard raw.count >= prefixLength + 2, raw.hasSuffix("]]") else { return nil }
        let inner = raw.dropFirst(prefixLength).dropLast(2)
        var pieces = inner.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard !pieces.isEmpty else { return nil }
        let target = pieces.removeFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        return (hasBang, target, pieces)
    }

    static func embedMarkdown(path: String, alias: String?) -> String {
        if let alias, !alias.isEmpty {
            return "![[\(path)|\(alias)]]"
        }
        return "![[\(path)]]"
    }

    static func embedSignatures(from content: String, vaultURL: URL?) -> [String] {
        segments(from: content, vaultURL: vaultURL).compactMap { segment in
            guard case .image(let vaultPath, let alias) = segment else { return nil }
            if let alias, !alias.isEmpty { return "\(vaultPath)|\(alias)" }
            return vaultPath
        }
    }

    private static func appendText(_ chunk: String, to segments: inout [NoteCardContentSegment]) {
        guard !chunk.isEmpty else { return }
        if case .text(let existing)? = segments.last {
            segments[segments.count - 1] = .text(existing + chunk)
        } else {
            segments.append(.text(chunk))
        }
    }

    /// Image embed markdown ranges (`![[photo.jpg]]` or `[[photo.jpg]]`) in source order.
    static func imageEmbedRanges(in content: String, vaultURL: URL?) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: embedPattern) else { return [] }
        let ns = content as NSString
        return regex.matches(in: content, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges > 1 else { return nil }
            let target = ns.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard VaultFilesystem.isImageEmbedTarget(target) else { return nil }
            return match.range
        }
    }
}

enum NoteCardEmbedEditingSupport {
    /// On the line above a hidden image embed, Enter should add a new line below the image.
    static func newlineBelowImageEmbed(
        in text: String,
        selectedRange: NSRange,
        vaultURL: URL?
    ) -> (text: String, selectedRange: NSRange)? {
        let ns = text as NSString
        let cursor = min(max(0, selectedRange.location + selectedRange.length), ns.length)
        guard cursor <= ns.length else { return nil }

        for embed in NoteCardEmbedSupport.imageEmbedRanges(in: text, vaultURL: vaultURL) {
            guard embed.location >= cursor else { continue }
            let gap = NSRange(location: cursor, length: embed.location - cursor)
            guard gap.length >= 0, isIgnorableGap(ns.substring(with: gap)) else { continue }

            let afterEmbed = embed.location + embed.length
            if afterEmbed < ns.length, ns.substring(with: NSRange(location: afterEmbed, length: 1)) == "\n" {
                return (text, NSRange(location: afterEmbed + 1, length: 0))
            }
            return MarkdownEditingSupport.insertText("\n", in: text, range: NSRange(location: afterEmbed, length: 0))
        }
        return nil
    }

    /// Arrow-down should skip hidden image embed tokens and land on the first line below.
    static func moveDownPastImageEmbed(
        in text: String,
        selectedRange: NSRange,
        vaultURL: URL?
    ) -> NSRange? {
        let ns = text as NSString
        let cursor = min(max(0, selectedRange.location + selectedRange.length), ns.length)

        for embed in NoteCardEmbedSupport.imageEmbedRanges(in: text, vaultURL: vaultURL) {
            guard cursor <= embed.location else { continue }
            let gap = NSRange(location: cursor, length: embed.location - cursor)
            guard gap.length >= 0, isIgnorableGap(ns.substring(with: gap)) else { continue }

            let afterEmbed = embed.location + embed.length
            if afterEmbed < ns.length, ns.substring(with: NSRange(location: afterEmbed, length: 1)) == "\n" {
                return NSRange(location: afterEmbed + 1, length: 0)
            }
            return NSRange(location: afterEmbed, length: 0)
        }
        return nil
    }

    private static func isIgnorableGap(_ gap: String) -> Bool {
        gap.allSatisfy { $0.isWhitespace }
    }

    /// Wraps a freshly inserted image embed. Leading newline when needed; no trailing newline —
    /// the caret sits at the end of the embed line and Enter adds a row below.
    static func normalizedAttachmentSnippet(_ snippet: String, in text: String, range: NSRange) -> String {
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("![["), trimmed.hasSuffix("]]") else { return snippet }

        let ns = text as NSString
        var normalized = trimmed
        if range.location > 0 {
            let previous = ns.substring(with: NSRange(location: range.location - 1, length: 1))
            if previous != "\n" {
                normalized = "\n" + normalized
            }
        }
        return normalized
    }

    /// Keeps exactly one newline after each image embed and removes blank spacer lines.
    static func sanitizeEmbedSpacing(in text: String, vaultURL: URL?) -> String {
        sanitizeEmbedSpacing(in: text, vaultURL: vaultURL, selectedRange: nil).text
    }

    static func sanitizeEmbedSpacing(
        in text: String,
        vaultURL: URL?,
        selectedRange: NSRange?
    ) -> (text: String, selectedRange: NSRange?) {
        var mutable = text
        var cursor = selectedRange
        var cursorLocation = selectedRange.map { $0.location + $0.length } ?? 0

        let initialEmbeds = NoteCardEmbedSupport.imageEmbedRanges(in: mutable, vaultURL: vaultURL)
        if let firstEmbed = initialEmbeds.first, firstEmbed.location > 0 {
            let prefix = String(mutable.prefix(firstEmbed.location))
            if prefix.allSatisfy({ $0.isWhitespace }) {
                mutable.removeFirst(firstEmbed.location)
                if cursorLocation >= firstEmbed.location {
                    cursorLocation -= firstEmbed.location
                }
            }
        }

        let embeds = NoteCardEmbedSupport.imageEmbedRanges(in: mutable, vaultURL: vaultURL)
        guard !embeds.isEmpty else {
            if selectedRange != nil {
                let length = (mutable as NSString).length
                let location = min(max(0, cursorLocation), length)
                return (mutable, NSRange(location: location, length: 0))
            }
            return (mutable, selectedRange)
        }

        for embed in embeds.reversed() {
            let after = embed.location + embed.length
            let ns = mutable as NSString
            guard after <= ns.length else { continue }

            var newlineEnd = after
            while newlineEnd < ns.length,
                  ns.substring(with: NSRange(location: newlineEnd, length: 1)) == "\n" {
                newlineEnd += 1
            }

            let trailingText = newlineEnd < ns.length
                ? ns.substring(from: newlineEnd)
                : ""
            let trailingIsBlank = trailingText.isEmpty || trailingText.allSatisfy(\.isWhitespace)

            if trailingIsBlank, newlineEnd > after + 1 {
                // Drop extra blank lines after an embed, but keep one newline for typing below the image.
                let extraStart = mutable.index(mutable.startIndex, offsetBy: after)
                let extraEnd = mutable.index(mutable.startIndex, offsetBy: newlineEnd)
                mutable.removeSubrange(extraStart..<extraEnd)
                if cursorLocation > after {
                    cursorLocation = max(after, cursorLocation - (newlineEnd - after))
                }
            } else if newlineEnd > after + 1 {
                let removed = newlineEnd - after - 1
                let extraStart = mutable.index(mutable.startIndex, offsetBy: after + 1)
                let extraEnd = mutable.index(mutable.startIndex, offsetBy: newlineEnd)
                mutable.removeSubrange(extraStart..<extraEnd)
                if cursorLocation > after + 1 {
                    cursorLocation = max(after + 1, cursorLocation - removed)
                }
            }
        }

        while (mutable as NSString).hasSuffix("\n\n") {
            mutable.removeLast()
            let length = (mutable as NSString).length
            if cursorLocation > length {
                cursorLocation = length
            } else if cursorLocation == length + 1 {
                cursorLocation = length
            }
        }

        if selectedRange != nil {
            let length = (mutable as NSString).length
            let location = min(max(0, cursorLocation), length)
            cursor = NSRange(location: location, length: 0)
        }
        return (mutable, cursor)
    }

    /// @deprecated alias — use sanitizeEmbedSpacing
    static func ensuringEditableTail(in text: String, vaultURL: URL?) -> String {
        sanitizeEmbedSpacing(in: text, vaultURL: vaultURL)
    }

    /// Places the caret at the end of the last image embed line.
    static func caretBelowLastImageEmbed(in text: String, vaultURL: URL?) -> NSRange? {
        guard let last = NoteCardEmbedSupport.imageEmbedRanges(in: text, vaultURL: vaultURL).last else { return nil }
        return NSRange(location: last.location + last.length, length: 0)
    }
}
