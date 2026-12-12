import Foundation

/// Reads and writes vault contents as real files on disk.
/// Notes → `.md`, canvases → `.canvas` JSON, folders → directories, images → copied as-is.
enum VaultFilesystem {
    static let noteExtensions: Set<String> = ["md", "markdown"]
    static let canvasExtension = "canvas"
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "bmp", "tiff"]

    static let welcomeNoteContent = """
    This is your new vault.

    Make a note, link ideas with [[wikilinks]], or open the graph view to explore connections.

    When you're ready, delete this note and make the vault your own.
    """

    // MARK: - Vault lifecycle

    /// Sandbox-safe location for built-in vaults created by Dreft.
    static func appContainerVaultsDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dreft/Vaults", isDirectory: true)
    }

    static func defaultVaultURL() -> URL {
        appContainerVaultsDirectory().appendingPathComponent("Dreft", isDirectory: true)
    }

    /// Creates the vault folder and a starter Welcome note.
    @discardableResult
    static func createVault(at vaultURL: URL, name: String) throws -> WorkspaceVault {
        try FileManager.default.createDirectory(at: vaultURL, withIntermediateDirectories: true)
        let welcomeURL = vaultURL.appendingPathComponent("Welcome.md")
        if !FileManager.default.fileExists(atPath: welcomeURL.path) {
            try welcomeNoteContent.write(to: welcomeURL, atomically: true, encoding: .utf8)
        }
        return WorkspaceVault(name: name, path: vaultURL.path)
    }

    /// Ensures the default Documents/Dreft vault exists.
    static func bootstrapDefaultVault() throws -> WorkspaceVault {
        let url = defaultVaultURL()
        return try createVault(at: url, name: url.lastPathComponent)
    }

    /// Creates a first-run vault folder named after the user's world with a personalized welcome note.
    static func bootstrapOnboardingVault(
        worldName: String,
        welcomeContent: String
    ) throws -> WorkspaceVault {
        let displayName = worldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderName = uniqueVaultFolderName(for: displayName)
        let vaultURL = appContainerVaultsDirectory().appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: vaultURL, withIntermediateDirectories: true)
        try welcomeContent.write(
            to: vaultURL.appendingPathComponent("Welcome.md"),
            atomically: true,
            encoding: .utf8
        )
        let vaultLabel = displayName.isEmpty ? folderName : displayName
        return WorkspaceVault(name: vaultLabel, path: vaultURL.path)
    }

    static func uniqueVaultFolderName(for worldName: String) -> String {
        let trimmed = worldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitized = sanitizeVaultFolderName(trimmed.isEmpty ? "Dreft" : trimmed)
        let root = appContainerVaultsDirectory()
        var candidate = sanitized
        var suffix = 2
        while FileManager.default.fileExists(atPath: root.appendingPathComponent(candidate, isDirectory: true).path) {
            candidate = "\(sanitized) \(suffix)"
            suffix += 1
        }
        return candidate
    }

    private static func sanitizeVaultFolderName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed = trimmed
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return collapsed.isEmpty ? "Dreft" : String(collapsed.prefix(64))
    }

    // MARK: - Scan

    struct ScanResult {
        var files: [WorkspaceFileEntry]
        var canvasSnapshots: [String: CanvasDocumentSnapshot]
        var issues: [VaultScanIssue]
    }

    struct ScanOptions {
        var existingFilesByPath: [String: WorkspaceFileEntry] = [:]
        var existingCanvasSnapshots: [String: CanvasDocumentSnapshot] = [:]
    }

    static func scan(vaultURL: URL, options: ScanOptions = ScanOptions()) -> ScanResult {
        var files: [WorkspaceFileEntry] = []
        var canvasSnapshots: [String: CanvasDocumentSnapshot] = [:]
        var issues: [VaultScanIssue] = []
        scanDirectory(
            vaultURL,
            vaultRoot: vaultURL,
            parentRelativePath: nil,
            options: options,
            into: &files,
            canvasSnapshots: &canvasSnapshots,
            issues: &issues
        )
        return ScanResult(files: files, canvasSnapshots: canvasSnapshots, issues: issues)
    }

    private static func scanDirectory(
        _ directoryURL: URL,
        vaultRoot: URL,
        parentRelativePath: String?,
        options: ScanOptions,
        into files: inout [WorkspaceFileEntry],
        canvasSnapshots: inout [String: CanvasDocumentSnapshot],
        issues: inout [VaultScanIssue]
    ) {
        let directoryPath = relativePath(for: directoryURL, vaultRoot: vaultRoot)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            issues.append(VaultScanIssue(
                path: directoryPath.isEmpty ? vaultRoot.lastPathComponent : directoryPath,
                message: "Couldn't read this folder."
            ))
            return
        }

        let sorted = items.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }

        for itemURL in sorted {
            let name = itemURL.lastPathComponent
            guard !name.hasPrefix(".") else { continue }

            let relativePath = relativePath(for: itemURL, vaultRoot: vaultRoot)
            let resourceValues = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .creationDateKey])
            let isDirectory = resourceValues?.isDirectory ?? false
            let modifiedAt = resourceValues?.contentModificationDate ?? Date()
            let createdAt = resourceValues?.creationDate ?? modifiedAt

            if isDirectory {
                files.append(WorkspaceFileEntry(
                    id: relativePath,
                    name: name,
                    kind: .folder,
                    parentFolderID: parentRelativePath,
                    relativePath: relativePath,
                    createdAt: createdAt,
                    modifiedAt: modifiedAt
                ))
                scanDirectory(
                    itemURL,
                    vaultRoot: vaultRoot,
                    parentRelativePath: relativePath,
                    options: options,
                    into: &files,
                    canvasSnapshots: &canvasSnapshots,
                    issues: &issues
                )
                continue
            }

            let ext = itemURL.pathExtension.lowercased()
            if noteExtensions.contains(ext) {
                let content: String
                if let existing = options.existingFilesByPath[relativePath],
                   existing.kind == .note,
                   timestampsMatch(existing.modifiedAt, modifiedAt) {
                    content = existing.noteContent
                } else {
                    do {
                        content = try String(contentsOf: itemURL, encoding: .utf8)
                    } catch {
                        issues.append(VaultScanIssue(path: relativePath, message: "Couldn't read this note."))
                        content = ""
                    }
                }
                let displayName = itemURL.deletingPathExtension().lastPathComponent
                files.append(WorkspaceFileEntry(
                    id: relativePath,
                    name: displayName,
                    kind: .note,
                    parentFolderID: parentRelativePath,
                    noteContent: content,
                    relativePath: relativePath,
                    createdAt: createdAt,
                    modifiedAt: modifiedAt
                ))
            } else if ext == canvasExtension {
                let displayName = itemURL.deletingPathExtension().lastPathComponent
                files.append(WorkspaceFileEntry(
                    id: relativePath,
                    name: displayName,
                    kind: .canvas,
                    parentFolderID: parentRelativePath,
                    relativePath: relativePath,
                    createdAt: createdAt,
                    modifiedAt: modifiedAt
                ))
                if let existing = options.existingFilesByPath[relativePath],
                   existing.kind == .canvas,
                   timestampsMatch(existing.modifiedAt, modifiedAt),
                   let cached = options.existingCanvasSnapshots[relativePath] {
                    canvasSnapshots[relativePath] = cached
                } else if let snapshot = readCanvas(at: itemURL) {
                    canvasSnapshots[relativePath] = snapshot
                } else {
                    issues.append(VaultScanIssue(
                        path: relativePath,
                        message: canvasReadIssue(at: itemURL)
                    ))
                }
            } else if imageExtensions.contains(ext) {
                files.append(WorkspaceFileEntry(
                    id: relativePath,
                    name: name,
                    kind: .image,
                    parentFolderID: parentRelativePath,
                    relativePath: relativePath,
                    createdAt: createdAt,
                    modifiedAt: modifiedAt
                ))
            }
        }
    }

    // MARK: - Write

    static func writeNote(_ file: WorkspaceFileEntry, vaultURL: URL) throws {
        guard file.kind == .note else { return }
        let url = vaultURL.appendingPathComponent(file.relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try file.noteContent.write(to: url, atomically: true, encoding: .utf8)
    }

    static func writeCanvas(_ snapshot: CanvasDocumentSnapshot, relativePath: String, vaultURL: URL) throws {
        let url = vaultURL.appendingPathComponent(relativePath)
        guard CanvasDocumentFormat.shouldOverwriteExistingFile(at: url, with: snapshot) else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        recordCanvasVersionIfNeeded(at: url, relativePath: relativePath, vaultURL: vaultURL)
        let data = try CanvasDocumentFormat.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    static let canvasVersionsFolder = ".dreft/versions"
    private static let canvasVersionInterval: TimeInterval = 60
    private static let canvasVersionLimit = 20

    static func canvasVersionsDirectory(forRelativePath relativePath: String, vaultURL: URL) -> URL {
        let sanitized = relativePath.replacingOccurrences(of: "/", with: "__")
        return vaultURL
            .appendingPathComponent(canvasVersionsFolder)
            .appendingPathComponent(sanitized)
    }

    /// Plain `Data.write` never creates system file versions on either platform,
    /// so snapshot the previous contents into a hidden folder before overwriting
    /// (throttled and pruned). Version history restores read from this folder.
    private static func recordCanvasVersionIfNeeded(at url: URL, relativePath: String, vaultURL: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }

        let dir = canvasVersionsDirectory(forRelativePath: relativePath, vaultURL: vaultURL)
        let existing = (try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let newest = existing
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max() ?? .distantPast
        guard Date().timeIntervalSince(newest) > canvasVersionInterval else { return }

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date())
                .replacingOccurrences(of: ":", with: "-")
            try fm.copyItem(at: url, to: dir.appendingPathComponent("\(stamp).canvas"))

            let all = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in all.dropFirst(canvasVersionLimit) {
                try? fm.removeItem(at: old)
            }
        } catch {
            // Versioning is best-effort; never block the actual save.
        }
    }

    // MARK: - Safe note saving

    /// What happened when Dreft tried to save one note.
    enum NoteWriteOutcome: Equatable {
        /// The note was saved. `modifiedAt` is the file's new date on disk.
        case written(modifiedAt: Date)
        /// The file already holds exactly this text, so nothing was written.
        case unchanged(modifiedAt: Date)
        /// The file exists but Dreft cannot read it as text. It is never replaced.
        case skippedUnreadable
        /// The file was changed (or removed) outside Dreft and Dreft has no edits of its own, so the file wins.
        case keptDiskVersion
        /// Both sides changed. The other version was kept as a separate file, then Dreft's text was saved.
        case writtenKeepingCopy(modifiedAt: Date, copyRelativePath: String)
    }

    /// Saves a note without ever destroying text Dreft has not seen.
    ///
    /// - `file.modifiedAt` must be the file's date the last time Dreft read or wrote it.
    /// - `editedInDreft` says whether the person changed this note in Dreft since then.
    static func writeNoteSafely(
        _ file: WorkspaceFileEntry,
        vaultURL: URL,
        editedInDreft: Bool
    ) throws -> NoteWriteOutcome {
        guard file.kind == .note else { return .keptDiskVersion }
        let fm = FileManager.default
        let url = vaultURL.appendingPathComponent(file.relativePath)

        guard fm.fileExists(atPath: url.path) else {
            // Removed outside Dreft. Bring it back only if the person typed something new.
            guard editedInDreft else { return .keptDiskVersion }
            try writeNote(file, vaultURL: vaultURL)
            return .written(modifiedAt: modificationDate(of: url) ?? Date())
        }

        let diskData = try Data(contentsOf: url)
        guard let diskText = String(data: diskData, encoding: .utf8) else {
            return .skippedUnreadable
        }
        let diskModifiedAt = modificationDate(of: url) ?? Date()
        if diskText == file.noteContent {
            return .unchanged(modifiedAt: diskModifiedAt)
        }

        let untouchedSinceLastSeen = timestampsMatch(diskModifiedAt, file.modifiedAt)
        if untouchedSinceLastSeen || diskText.isEmpty {
            try writeNote(file, vaultURL: vaultURL)
            return .written(modifiedAt: modificationDate(of: url) ?? Date())
        }

        // The file changed outside Dreft (another app, another device, a sync service).
        guard editedInDreft else { return .keptDiskVersion }

        let copyPath = conflictCopyRelativePath(for: file.relativePath, vaultURL: vaultURL)
        try fm.copyItem(at: url, to: vaultURL.appendingPathComponent(copyPath))
        try writeNote(file, vaultURL: vaultURL)
        return .writtenKeepingCopy(
            modifiedAt: modificationDate(of: url) ?? Date(),
            copyRelativePath: copyPath
        )
    }

    static func modificationDate(of url: URL) -> Date? {
        // A fresh URL value, because URL caches resource values after the first read.
        let fresh = URL(fileURLWithPath: url.path)
        return try? fresh.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    static func modificationDate(relativePath: String, vaultURL: URL) -> Date? {
        modificationDate(of: vaultURL.appendingPathComponent(relativePath))
    }

    /// `Folder/Name.md` becomes `Folder/Name (other version 2026-12-12 17.45.03).md`.
    static func conflictCopyRelativePath(for relativePath: String, vaultURL: URL, now: Date = Date()) -> String {
        let ns = relativePath as NSString
        let ext = ns.pathExtension
        let folder = ns.deletingLastPathComponent
        let base = (ns.lastPathComponent as NSString).deletingPathExtension
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = formatter.string(from: now)
        var attempt = 0
        while true {
            let suffix = attempt == 0 ? "" : " \(attempt + 1)"
            let name = "\(base) (other version \(stamp)\(suffix))" + (ext.isEmpty ? "" : ".\(ext)")
            let candidate = folder.isEmpty ? name : "\(folder)/\(name)"
            if !FileManager.default.fileExists(atPath: vaultURL.appendingPathComponent(candidate).path) {
                return candidate
            }
            attempt += 1
        }
    }

    static let canvasAssetsFolder = ".dreft/assets"

    /// Saves image bytes for a canvas card and returns the vault-relative path.
    static func saveCanvasImage(
        data: Data,
        vaultURL: URL,
        suggestedName: String? = nil
    ) throws -> String {
        let ext = preferredImageExtension(for: data)
        let base = sanitizedFilename(suggestedName) ?? "image"
        let fileName = "\(base)-\(UUID().uuidString.prefix(8)).\(ext)"
        let relativePath = "\(canvasAssetsFolder)/\(fileName)"
        let url = vaultURL.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return relativePath
    }

    static func imageData(at relativePath: String, vaultURL: URL) -> Data? {
        let url = vaultURL.appendingPathComponent(relativePath)
        return try? Data(contentsOf: url)
    }

    /// Loads canvas asset bytes, trying direct path then fuzzy embed resolution (off main thread only).
    static func imageDataForCanvasAsset(relativePath: String, vaultURL: URL) -> Data? {
        if let data = imageData(at: relativePath, vaultURL: vaultURL) {
            return data
        }
        let embedTarget = (relativePath as NSString).lastPathComponent
        guard !embedTarget.isEmpty,
              let resolved = resolveCanvasAssetPath(for: embedTarget, vaultURL: vaultURL),
              resolved != relativePath else {
            return nil
        }
        return imageData(at: resolved, vaultURL: vaultURL)
    }

    /// Resolves `![[target]]` embeds to a vault-relative asset path when possible.
    static func resolveCanvasAssetPath(for embedTarget: String, vaultURL: URL) -> String? {
        let trimmed = embedTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let existing = existingCanvasAssetPath(for: trimmed, vaultURL: vaultURL) {
            return existing
        }

        let fileName = (trimmed as NSString).lastPathComponent
        guard !fileName.isEmpty else { return nil }

        let assetsDirectory = vaultURL.appendingPathComponent(canvasAssetsFolder, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: assetsDirectory.path) else {
            return nil
        }

        if files.contains(fileName) {
            return "\(canvasAssetsFolder)/\(fileName)"
        }

        let stem = (fileName as NSString).deletingPathExtension
        if let match = files.first(where: { ($0 as NSString).deletingPathExtension == stem }) {
            return "\(canvasAssetsFolder)/\(match)"
        }

        if !stem.isEmpty,
           let prefixMatch = files.first(where: { ($0 as NSString).deletingPathExtension.hasPrefix(stem) }) {
            return "\(canvasAssetsFolder)/\(prefixMatch)"
        }

        return nil
    }

    /// Best-effort vault path for an image embed target, even before the file is confirmed on disk.
    static func preferredCanvasAssetPath(for embedTarget: String) -> String {
        let trimmed = embedTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("/") { return trimmed }
        return "\(canvasAssetsFolder)/\((trimmed as NSString).lastPathComponent)"
    }

    private static func existingCanvasAssetPath(for trimmed: String, vaultURL: URL) -> String? {
        let directURL = fileURL(relativePath: trimmed, vaultURL: vaultURL)
        if FileManager.default.fileExists(atPath: directURL.path) {
            return trimmed
        }

        let fileName = (trimmed as NSString).lastPathComponent
        let assetsPath = "\(canvasAssetsFolder)/\(fileName)"
        let assetsURL = fileURL(relativePath: assetsPath, vaultURL: vaultURL)
        if FileManager.default.fileExists(atPath: assetsURL.path) {
            return assetsPath
        }

        return nil
    }

    static func isImageEmbedTarget(_ target: String) -> Bool {
        let ext = (target as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    static func readNoteContent(relativePath: String, vaultURL: URL) -> String? {
        let url = vaultURL.appendingPathComponent(relativePath)
        return try? String(contentsOf: url, encoding: .utf8)
    }

    static func deleteCanvasAsset(at relativePath: String, vaultURL: URL) {
        let url = vaultURL.appendingPathComponent(relativePath)
        try? FileManager.default.removeItem(at: url)
    }

    /// True when `content` holds inline base64 rather than a vault-relative file path.
    static func isEmbeddedImageContent(_ content: String) -> Bool {
        guard !content.isEmpty else { return false }
        if content.hasPrefix("\(canvasAssetsFolder)/") { return false }
        if content.contains("/") { return false }
        if content.count < 512,
           content.contains(".") {
            let ext = (content as NSString).pathExtension.lowercased()
            if imageExtensions.contains(ext) { return false }
        }
        return Data(base64Encoded: content, options: .ignoreUnknownCharacters) != nil
    }

    static func migrateEmbeddedImages(in snapshot: inout CanvasDocumentSnapshot, vaultURL: URL) {
        for index in snapshot.cards.indices {
            guard snapshot.cards[index].kind == .image else { continue }
            let content = snapshot.cards[index].content
            guard isEmbeddedImageContent(content),
                  let data = Data(base64Encoded: content, options: .ignoreUnknownCharacters) else { continue }
            if let path = try? saveCanvasImage(
                data: data,
                vaultURL: vaultURL,
                suggestedName: snapshot.cards[index].title
            ) {
                snapshot.cards[index].content = path
            }
        }
    }

    static func preferredImageExtension(for data: Data) -> String {
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.starts(with: [0x47, 0x49, 0x46]) { return "gif" }
        if data.count >= 12,
           data[0] == 0x52, data[1] == 0x49, data[2] == 0x46, data[3] == 0x46,
           data[8] == 0x57, data[9] == 0x45, data[10] == 0x42, data[11] == 0x50 { return "webp" }
        return "png"
    }

    private static func sanitizedFilename(_ name: String?) -> String? {
        guard var name, !name.isEmpty else { return nil }
        name = (name as NSString).deletingPathExtension
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let result = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return result.isEmpty ? nil : result.lowercased()
    }

    static func writeCanvases(
        _ snapshots: [String: CanvasDocumentSnapshot],
        vaultURL: URL,
        additionalReferencedPaths: Set<String> = [],
        referenceSnapshots: [String: CanvasDocumentSnapshot]? = nil
    ) -> VaultBatchWriteResult {
        var result = VaultBatchWriteResult()
        for (relativePath, var snapshot) in snapshots {
            migrateEmbeddedImages(in: &snapshot, vaultURL: vaultURL)
            do {
                try writeCanvas(snapshot, relativePath: relativePath, vaultURL: vaultURL)
            } catch {
                result.failures.append((relativePath, error))
            }
        }
        if !result.hasFailures {
            pruneOrphanedCanvasAssets(
                vaultURL: vaultURL,
                pendingSnapshots: referenceSnapshots ?? snapshots,
                additionalReferencedPaths: additionalReferencedPaths
            )
        }
        return result
    }

    /// Asset paths referenced by a snapshot that are missing on disk.
    static func missingCanvasAssetPaths(
        in snapshot: CanvasDocumentSnapshot,
        vaultURL: URL
    ) -> [String] {
        canvasAssetPaths(in: snapshot, vaultURL: vaultURL)
            .filter { relativePath in
                !FileManager.default.fileExists(
                    atPath: vaultURL.appendingPathComponent(relativePath).path
                )
            }
            .sorted()
    }

    /// Asset paths referenced by image cards across on-disk and pending canvas documents.
    static func referencedCanvasAssetPaths(
        vaultURL: URL,
        pendingSnapshots: [String: CanvasDocumentSnapshot] = [:],
        additionalReferencedPaths: Set<String> = []
    ) -> Set<String> {
        var referenced = additionalReferencedPaths
        enumerateCanvasFiles(vaultURL: vaultURL) { url in
            guard let snapshot = readCanvas(at: url) else { return }
            referenced.formUnion(canvasAssetPaths(in: snapshot, vaultURL: vaultURL))
        }
        // Keep images of canvases sitting in the trash so restoring them works.
        let trashURL = vaultURL.appendingPathComponent(trashFolder, isDirectory: true)
        enumerateCanvasFiles(in: trashURL, vaultRoot: vaultURL) { url in
            guard let snapshot = readCanvas(at: url) else { return }
            referenced.formUnion(canvasAssetPaths(in: snapshot, vaultURL: vaultURL))
        }
        for snapshot in pendingSnapshots.values {
            referenced.formUnion(canvasAssetPaths(in: snapshot, vaultURL: vaultURL))
        }
        // Images placed straight into a note (not on a canvas) are in use too,
        // including notes sitting in the trash.
        enumerateNoteFiles(in: vaultURL) { url in
            guard let body = try? String(contentsOf: url, encoding: .utf8) else { return }
            referenced.formUnion(noteAssetPaths(in: body, vaultURL: vaultURL))
        }
        enumerateNoteFiles(in: trashURL) { url in
            guard let body = try? String(contentsOf: url, encoding: .utf8) else { return }
            referenced.formUnion(noteAssetPaths(in: body, vaultURL: vaultURL))
        }
        return referenced
    }

    /// Image files that a note's text points at.
    static func noteAssetPaths(in markdown: String, vaultURL: URL?) -> Set<String> {
        guard markdown.contains("[[") else { return [] }
        var paths = Set<String>()
        for path in NoteCardEmbedSupport.imagePaths(from: markdown, vaultURL: vaultURL) {
            insertResolvedAssetPath(path, vaultURL: vaultURL, into: &paths)
        }
        return paths
    }

    private static func enumerateNoteFiles(in directoryURL: URL, body: (URL) -> Void) {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for itemURL in items {
            if (try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                enumerateNoteFiles(in: itemURL, body: body)
            } else if noteExtensions.contains(itemURL.pathExtension.lowercased()) {
                body(itemURL)
            }
        }
    }

    static func canvasAssetPaths(in snapshot: CanvasDocumentSnapshot, vaultURL: URL? = nil) -> Set<String> {
        var paths = Set<String>()
        for card in snapshot.cards {
            switch card.kind {
            case .image:
                let content = card.content
                if content.hasPrefix("\(canvasAssetsFolder)/") {
                    paths.insert(content)
                }
            case .note, .text:
                let markdown: String
                if let path = CanvasCardContent.linkedNotePath(for: card),
                   let vaultURL,
                   let body = readNoteContent(relativePath: path, vaultURL: vaultURL) {
                    markdown = body
                } else {
                    markdown = card.content
                }
                for path in NoteCardEmbedSupport.imagePaths(from: markdown, vaultURL: vaultURL) {
                    insertResolvedAssetPath(path, vaultURL: vaultURL, into: &paths)
                }
            }
        }
        return paths
    }

    private static func insertResolvedAssetPath(
        _ path: String,
        vaultURL: URL?,
        into paths: inout Set<String>
    ) {
        paths.insert(path)
        guard let vaultURL else { return }
        let target = (path as NSString).lastPathComponent
        if let resolved = resolveCanvasAssetPath(for: target, vaultURL: vaultURL) {
            paths.insert(resolved)
        }
    }

    /// Deletes files in `.dreft/assets/` that no canvas document references.
    static func pruneOrphanedCanvasAssets(
        vaultURL: URL,
        pendingSnapshots: [String: CanvasDocumentSnapshot] = [:],
        additionalReferencedPaths: Set<String> = []
    ) {
        if hasUnreadableCanvasFiles(vaultURL: vaultURL) {
            return
        }
        let referenced = referencedCanvasAssetPaths(
            vaultURL: vaultURL,
            pendingSnapshots: pendingSnapshots,
            additionalReferencedPaths: additionalReferencedPaths
        )
        let assetsDirectory = vaultURL.appendingPathComponent(canvasAssetsFolder, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: assetsDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        for fileURL in files {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else { continue }
            let relativePath = relativePath(for: fileURL, vaultRoot: vaultURL)
            if !referenced.contains(relativePath) {
                // Unused images go to the trash folder (kept 30 days) instead of being destroyed.
                if (try? delete(relativePath: relativePath, vaultURL: vaultURL)) == nil {
                    continue
                }
            }
        }
    }

    private static func hasUnreadableCanvasFiles(vaultURL: URL) -> Bool {
        var foundUnreadable = false
        enumerateCanvasFiles(vaultURL: vaultURL) { url in
            if readCanvas(at: url) == nil {
                foundUnreadable = true
            }
        }
        return foundUnreadable
    }

    private static func enumerateCanvasFiles(vaultURL: URL, _ body: (URL) -> Void) {
        enumerateCanvasFiles(in: vaultURL, vaultRoot: vaultURL, body: body)
    }

    private static func enumerateCanvasFiles(in directoryURL: URL, vaultRoot: URL, body: (URL) -> Void) {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        for itemURL in items {
            if (try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                enumerateCanvasFiles(in: itemURL, vaultRoot: vaultRoot, body: body)
            } else if itemURL.pathExtension.lowercased() == canvasExtension {
                body(itemURL)
            }
        }
    }

    // MARK: - Create

    static func makeRelativePath(name: String, kind: WorkspaceFileKind, parentRelativePath: String?) -> String {
        let fileName: String = switch kind {
        case .note: "\(name).md"
        case .canvas: "\(name).canvas"
        case .folder: name
        case .image: name
        }
        if let parent = parentRelativePath, !parent.isEmpty {
            return "\(parent)/\(fileName)"
        }
        return fileName
    }

    static func createNote(relativePath: String, vaultURL: URL, content: String = "") throws {
        let url = vaultURL.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static func createCanvas(relativePath: String, vaultURL: URL) throws {
        let url = vaultURL.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            let empty = CanvasDocumentSnapshot(cards: [], edges: [], transform: CanvasViewTransform())
            try writeCanvas(empty, relativePath: relativePath, vaultURL: vaultURL)
        }
    }

    /// Seeds a personalized onboarding workspace: linked notes, canvas layout, and wikilinks for graph view.
    @discardableResult
    static func seedOnboardingStarterPack(
        vaultURL: URL,
        worldName: String,
        creatorType: CreatorType
    ) throws -> String {
        let pack = OnboardingStarterPack.make(worldName: worldName, creatorType: creatorType)
        for note in pack.notes {
            try createNote(relativePath: note.relativePath, vaultURL: vaultURL, content: note.content)
        }
        try writeCanvas(pack.canvas, relativePath: pack.canvasRelativePath, vaultURL: vaultURL)
        return pack.canvasRelativePath
    }

    /// Legacy entry point — delegates to `seedOnboardingStarterPack`.
    @discardableResult
    static func seedOnboardingSampleContent(
        vaultURL: URL,
        worldName: String,
        creatorType: CreatorType
    ) throws -> String {
        try seedOnboardingStarterPack(vaultURL: vaultURL, worldName: worldName, creatorType: creatorType)
    }

    static func createFolder(relativePath: String, vaultURL: URL) throws {
        let url = vaultURL.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    // MARK: - Rename / move / delete

    static func renameOnDisk(
        from oldRelativePath: String,
        to newRelativePath: String,
        vaultURL: URL
    ) throws {
        let source = vaultURL.appendingPathComponent(oldRelativePath)
        let destination = vaultURL.appendingPathComponent(newRelativePath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source, to: destination)
    }

    // MARK: - Trash

    /// Deleted files are moved here (not destroyed) so they can be recovered.
    /// Hidden folder, so it never shows in the sidebar or graph.
    static let trashFolder = ".dreft/trash"
    private static let trashRetention: TimeInterval = 60 * 60 * 24 * 30

    /// Moves a file or folder into `.dreft/trash/<timestamp>/<relativePath>`.
    /// Image assets used by trashed canvases are kept (see `referencedCanvasAssetPaths`),
    /// so a restored canvas still has its pictures.
    static func delete(relativePath: String, vaultURL: URL) throws {
        let fm = FileManager.default
        let source = vaultURL.appendingPathComponent(relativePath)
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let batch = vaultURL
            .appendingPathComponent(trashFolder, isDirectory: true)
            .appendingPathComponent(stamp + "-" + UUID().uuidString.prefix(4), isDirectory: true)
        let destination = batch.appendingPathComponent(relativePath)
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: source, to: destination)
        purgeExpiredTrash(vaultURL: vaultURL)
    }

    /// Permanently removes trash batches older than 30 days. Best-effort.
    static func purgeExpiredTrash(vaultURL: URL) {
        let fm = FileManager.default
        let trashURL = vaultURL.appendingPathComponent(trashFolder, isDirectory: true)
        guard let batches = try? fm.contentsOfDirectory(
            at: trashURL,
            includingPropertiesForKeys: [.creationDateKey]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-trashRetention)
        for batch in batches {
            let created = (try? batch.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            if created < cutoff {
                try? fm.removeItem(at: batch)
            }
        }
    }

    static func duplicate(relativePath: String, newRelativePath: String, vaultURL: URL) throws {
        let source = vaultURL.appendingPathComponent(relativePath)
        let destination = vaultURL.appendingPathComponent(newRelativePath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: destination)
    }

    // MARK: - Helpers

    private static func timestampsMatch(_ lhs: Date, _ rhs: Date) -> Bool {
        abs(lhs.timeIntervalSince1970 - rhs.timeIntervalSince1970) < 0.001
    }

    static func fileURL(relativePath: String, vaultURL: URL) -> URL {
        vaultURL.appendingPathComponent(relativePath)
    }

    static func relativePath(for fileURL: URL, vaultRoot: URL) -> String {
        let root = vaultRoot.standardizedFileURL.path
        let full = fileURL.standardizedFileURL.path
        guard full.hasPrefix(root) else { return fileURL.lastPathComponent }
        var relative = String(full.dropFirst(root.count))
        if relative.hasPrefix("/") { relative.removeFirst() }
        return relative
    }

    static func readCanvas(at url: URL) -> CanvasDocumentSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if case .success(let snapshot) = CanvasDocumentFormat.read(from: data) {
            return snapshot
        }
        return nil
    }

    static func canvasReadIssue(at url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else {
            return "Canvas file is missing or invalid."
        }
        switch CanvasDocumentFormat.read(from: data) {
        case .success:
            return "Canvas file is missing or invalid."
        case .unsupportedVersion(let version):
            return "This canvas uses an unsupported format (version \(version))."
        case .invalid:
            return "Canvas file is missing or invalid."
        }
    }

    static func uniqueRelativePath(
        baseName: String,
        kind: WorkspaceFileKind,
        parentRelativePath: String?,
        vaultURL: URL
    ) -> String {
        var candidate = makeRelativePath(name: baseName, kind: kind, parentRelativePath: parentRelativePath)
        var index = 1
        while FileManager.default.fileExists(atPath: vaultURL.appendingPathComponent(candidate).path) {
            let numbered = kind == .folder ? "\(baseName) \(index)" : "\(baseName) \(index)"
            candidate = makeRelativePath(name: numbered, kind: kind, parentRelativePath: parentRelativePath)
            index += 1
        }
        return candidate
    }

    static func renamedRelativePath(
        file: WorkspaceFileEntry,
        newDisplayName: String
    ) -> String {
        let parent = (file.relativePath as NSString).deletingLastPathComponent
        let parentPrefix = parent.isEmpty ? "" : parent + "/"
        let ext: String = switch file.kind {
        case .note: ".md"
        case .canvas: ".canvas"
        case .folder: ""
        case .image: (file.relativePath as NSString).pathExtension.isEmpty
            ? ""
            : ".\((file.relativePath as NSString).pathExtension)"
        }
        if file.kind == .folder {
            return parentPrefix + newDisplayName
        }
        return parentPrefix + newDisplayName + ext
    }
}
