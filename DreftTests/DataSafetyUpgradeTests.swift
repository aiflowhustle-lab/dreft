import XCTest
@testable import Dreft

final class DataSafetyUpgradeTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("DreftUpgradeTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    // MARK: - Fix 1: empty canvas + orphan prune

    @MainActor
    func testEmptyKnownCanvasIsIncludedInSnapshotAll() {
        let registry = CanvasDocumentRegistry()
        let canvasID = "Characters/test.canvas"
        _ = registry.store(for: canvasID)
        let snapshots = registry.snapshotAll(validIDs: [canvasID])
        XCTAssertEqual(snapshots[canvasID]?.cards.count, 0)
    }

    @MainActor
    func testUntouchedLazyCanvasIsSkippedInSnapshotAll() {
        let registry = CanvasDocumentRegistry()
        let snapshots = registry.snapshotAll(validIDs: ["NeverOpened.canvas"])
        XCTAssertTrue(snapshots.isEmpty)
    }

    func testOrphanPruneKeepsPendingInMemoryAsset() throws {
        let vaultURL = tempRoot.appendingPathComponent("Vault", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultURL, withIntermediateDirectories: true)

        let assetsDir = vaultURL.appendingPathComponent(".dreft/assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        let assetPath = ".dreft/assets/photo.png"
        let assetURL = vaultURL.appendingPathComponent(assetPath)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: assetURL)

        let card = CanvasCard(
            id: "img-1",
            kind: .image,
            x: 0, y: 0, width: 200, height: 150,
            content: assetPath
        )
        let pending = CanvasDocumentSnapshot(
            cards: [card],
            edges: [],
            transform: CanvasViewTransform()
        )
        let snapshots = ["New.canvas": pending]

        _ = VaultFilesystem.writeCanvases(snapshots, vaultURL: vaultURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: assetURL.path))
    }

    func testOrphanPruneSkippedWhenCanvasWriteFails() throws {
        let vaultURL = tempRoot.appendingPathComponent("VaultFail", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultURL, withIntermediateDirectories: true)

        let assetsDir = vaultURL.appendingPathComponent(".dreft/assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        let assetURL = assetsDir.appendingPathComponent("orphan.png")
        try Data([0xFF, 0xD8, 0xFF]).write(to: assetURL)

        let invalidPath = String(repeating: "x", count: 300) + ".canvas"
        let snapshots = [
            invalidPath: CanvasDocumentSnapshot(cards: [], edges: [], transform: CanvasViewTransform())
        ]

        let result = VaultFilesystem.writeCanvases(snapshots, vaultURL: vaultURL)
        XCTAssertTrue(result.hasFailures)
        XCTAssertTrue(FileManager.default.fileExists(atPath: assetURL.path))
    }

    func testOrphanPruneSkippedWhenUnreadableCanvasExistsOnDisk() throws {
        let vaultURL = tempRoot.appendingPathComponent("VaultUnreadable", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultURL, withIntermediateDirectories: true)

        let corruptCanvas = vaultURL.appendingPathComponent("broken.canvas")
        try Data("{ broken".utf8).write(to: corruptCanvas)

        let assetsDir = vaultURL.appendingPathComponent(".dreft/assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        let assetURL = assetsDir.appendingPathComponent("protected.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: assetURL)

        let snapshots = [
            "other.canvas": CanvasDocumentSnapshot(cards: [], edges: [], transform: CanvasViewTransform())
        ]
        _ = VaultFilesystem.writeCanvases(snapshots, vaultURL: vaultURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: assetURL.path))
    }

    // MARK: - Fix 3: workspace.json backup

    func testWorkspaceRestoresFromBackupWhenPrimaryIsCorrupt() throws {
        let dreftDir = tempRoot.appendingPathComponent("DreftSettings", isDirectory: true)
        let state = samplePersistedState(vaultName: "Upgrade Vault")

        try WorkspacePersistence.save(state, to: dreftDir)
        try WorkspacePersistence.save(state, to: dreftDir)

        let workspaceURL = WorkspacePersistence.workspaceFileURL(in: dreftDir)
        try Data("{ not valid json".utf8).write(to: workspaceURL)

        let loaded = WorkspacePersistence.load(from: dreftDir)
        XCTAssertTrue(loaded.restoredFromBackup)
        XCTAssertEqual(loaded.state?.vaults.first?.name, "Upgrade Vault")
    }

    func testCorruptPrimaryDoesNotOverwriteGoodBackup() throws {
        let dreftDir = tempRoot.appendingPathComponent("DreftBackupGuard", isDirectory: true)
        let state = samplePersistedState(vaultName: "Protected")

        try WorkspacePersistence.save(state, to: dreftDir)
        try WorkspacePersistence.save(state, to: dreftDir)

        let workspaceURL = WorkspacePersistence.workspaceFileURL(in: dreftDir)
        try Data("broken".utf8).write(to: workspaceURL)

        let brokenSave = PersistedAppState(
            vaults: [WorkspaceVault(name: "Broken", path: "/tmp/broken")],
            activeVaultID: nil,
            vaultSnapshots: [:],
            currentWorkspace: VaultWorkspaceSnapshot(
                tabs: [], activeTabID: "", selectedFileID: nil, expandedFolderIDs: []
            ),
            sortOrder: .nameAscending
        )
        try WorkspacePersistence.save(brokenSave, to: dreftDir)

        let backupURL = WorkspacePersistence.backupFileURL(in: dreftDir)
        let backupData = try Data(contentsOf: backupURL)
        XCTAssertTrue(backupData.contains(Data("Protected".utf8)))
    }

    // MARK: - Fix 4: canvas version + migration

    func testObsidianJSONCanvasLoads() throws {
        let obsidian = """
        {
          "nodes": [
            {
              "id": "node-a",
              "type": "text",
              "x": 10,
              "y": 20,
              "width": 200,
              "height": 80,
              "text": "Hello"
            },
            {
              "id": "node-b",
              "type": "file",
              "x": 300,
              "y": 20,
              "width": 260,
              "height": 180,
              "file": "Characters/hero.md"
            }
          ],
          "edges": [
            {
              "id": "edge-1",
              "fromNode": "node-a",
              "fromSide": "right",
              "toNode": "node-b",
              "toSide": "left"
            }
          ]
        }
        """
        let outcome = CanvasDocumentFormat.read(from: Data(obsidian.utf8))
        guard case .success(let snapshot) = outcome else {
            return XCTFail("Expected Obsidian canvas to load")
        }
        XCTAssertEqual(snapshot.cards.count, 2)
        XCTAssertEqual(snapshot.edges.count, 1)
        XCTAssertEqual(snapshot.cards.first?.content, "Hello")
        XCTAssertEqual(snapshot.cards.last?.content, "Characters/hero.md")
    }

    func testGraphLayoutGroupsPersistPerVault() throws {
        let vaultURL = tempRoot.appendingPathComponent("GraphVault", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultURL, withIntermediateDirectories: true)

        let groupID = UUID()
        let state = GraphLayoutState(
            positions: ["note.md": CGPoint(x: 120, y: 80)],
            groups: [
                GraphLayoutGroup(id: groupID, query: "file:characters", colorHex: "#E05252")
            ]
        )
        GraphLayoutPersistence.save(state, vaultURL: vaultURL)

        let loaded = GraphLayoutPersistence.load(vaultURL: vaultURL)
        XCTAssertEqual(loaded.positions["note.md"], CGPoint(x: 120, y: 80))
        XCTAssertEqual(loaded.groups.count, 1)
        XCTAssertEqual(loaded.groups.first?.id, groupID)
        XCTAssertEqual(loaded.groups.first?.query, "file:characters")
        XCTAssertEqual(loaded.groups.first?.colorHex, "#E05252")
    }

    func testLegacyCanvasWithoutVersionLoads() throws {
        let legacy = """
        {
          "cards": [],
          "edges": [],
          "transform": { "x": 0, "y": 0, "zoom": 1 }
        }
        """
        let outcome = CanvasDocumentFormat.read(from: Data(legacy.utf8))
        guard case .success(let snapshot) = outcome else {
            return XCTFail("Expected legacy canvas to load")
        }
        XCTAssertEqual(snapshot.transform.zoom, 1)
    }

    func testCanvasRoundTripWritesVersion() throws {
        let snapshot = CanvasDocumentSnapshot(
            cards: [CanvasCard.make(kind: .text, at: .zero)],
            edges: [],
            transform: CanvasViewTransform()
        )
        let data = try CanvasDocumentFormat.encode(snapshot)

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(json?["version"] as? Int, CanvasDocumentFormat.currentVersion)

        guard case .success(let decoded) = CanvasDocumentFormat.read(from: data) else {
            return XCTFail("Expected encoded canvas to decode")
        }
        XCTAssertEqual(decoded.cards.count, 1)
    }

    func testCorruptCanvasIsNotOverwrittenByEmptySnapshot() throws {
        let canvasURL = tempRoot.appendingPathComponent("broken.canvas")
        try Data("{ broken".utf8).write(to: canvasURL)

        let empty = CanvasDocumentSnapshot(cards: [], edges: [], transform: CanvasViewTransform())
        XCTAssertFalse(CanvasDocumentFormat.shouldOverwriteExistingFile(at: canvasURL, with: empty))

        let panned = CanvasDocumentSnapshot(
            cards: [],
            edges: [],
            transform: CanvasViewTransform(x: 40, y: 20, zoom: 1.2)
        )
        XCTAssertFalse(CanvasDocumentFormat.shouldOverwriteExistingFile(at: canvasURL, with: panned))
    }

    func testCorruptCanvasCanBeReplacedWhenUserAddsContent() throws {
        let canvasURL = tempRoot.appendingPathComponent("recover.canvas")
        try Data("{ broken".utf8).write(to: canvasURL)

        let withCard = CanvasDocumentSnapshot(
            cards: [CanvasCard.make(kind: .text, at: .zero)],
            edges: [],
            transform: CanvasViewTransform()
        )
        XCTAssertTrue(CanvasDocumentFormat.shouldOverwriteExistingFile(at: canvasURL, with: withCard))
    }

    func testClearedCanvasCanOverwriteValidCanvas() throws {
        let vaultURL = tempRoot.appendingPathComponent("VaultClear", isDirectory: true)
        let snapshot = CanvasDocumentSnapshot(
            cards: [CanvasCard.make(kind: .note, at: CGPoint(x: 100, y: 100))],
            edges: [],
            transform: CanvasViewTransform()
        )
        try VaultFilesystem.writeCanvas(snapshot, relativePath: "test.canvas", vaultURL: vaultURL)

        let empty = CanvasDocumentSnapshot(cards: [], edges: [], transform: CanvasViewTransform())
        try VaultFilesystem.writeCanvas(empty, relativePath: "test.canvas", vaultURL: vaultURL)

        let readBack = VaultFilesystem.readCanvas(at: vaultURL.appendingPathComponent("test.canvas"))
        XCTAssertEqual(readBack?.cards.count, 0)
    }

    // MARK: - Tier 2 trust

    func testShippedSidebarPanelsExcludeStubPanels() {
        XCTAssertTrue(SidebarPanel.shippedPanels.contains(.files))
        XCTAssertTrue(SidebarPanel.shippedPanels.contains(.search))
        XCTAssertTrue(SidebarPanel.shippedPanels.contains(.tags))
        XCTAssertTrue(SidebarPanel.shippedPanels.contains(.bookmarks))
        XCTAssertFalse(SidebarPanel.shippedPanels.contains(.allProperties))
        XCTAssertEqual(SidebarPanel.normalized(.allProperties), .files)
    }

    func testNoteTagParserFindsInlineAndFrontmatterTags() {
        let content = """
        ---
        tags: project, area/work
        ---

        # Welcome

        This note is #launch ready.
        """
        let tags = NoteTagParser.tags(in: content)
        XCTAssertTrue(tags.contains("project"))
        XCTAssertTrue(tags.contains("area/work"))
        XCTAssertTrue(tags.contains("launch"))
    }

    func testVaultTagIndexGroupsFilesByTag() {
        let files = [
            WorkspaceFileEntry(
                name: "A",
                kind: .note,
                noteContent: "#alpha #shared",
                relativePath: "A.md"
            ),
            WorkspaceFileEntry(
                name: "B",
                kind: .note,
                noteContent: "#beta #shared",
                relativePath: "B.md"
            ),
        ]
        let records = VaultTagIndex.records(from: files)
        XCTAssertEqual(records.first(where: { $0.tag == "shared" })?.count, 2)
        XCTAssertEqual(VaultTagIndex.files(withTag: "alpha", in: files).count, 1)
    }

    func testWelcomeNoteDoesNotMentionImporter() {
        XCTAssertFalse(VaultFilesystem.welcomeNoteContent.localizedCaseInsensitiveContains("importer"))
        XCTAssertTrue(VaultFilesystem.welcomeNoteContent.localizedCaseInsensitiveContains("wikilinks"))
    }

    func testVaultAccessibilityIssueForMissingExternalVault() {
        let vault = WorkspaceVault(
            name: "Missing",
            path: tempRoot.appendingPathComponent("DoesNotExist", isDirectory: true).path,
            securityScopedBookmark: nil
        )
        XCTAssertNotNil(VaultSecurityAccess.accessibilityIssue(for: vault))
    }

    // MARK: - Helpers

    private func samplePersistedState(vaultName: String) -> PersistedAppState {
        let vault = WorkspaceVault(name: vaultName, path: tempRoot.appendingPathComponent(vaultName).path)
        let workspace = VaultWorkspaceSnapshot(
            tabs: [WorkspaceTab(id: "tab-1", title: "Home", kind: .canvas, fileID: nil)],
            activeTabID: "tab-1",
            selectedFileID: nil,
            expandedFolderIDs: []
        )
        return PersistedAppState(
            vaults: [vault],
            activeVaultID: vault.id,
            vaultSnapshots: [vault.id: workspace],
            currentWorkspace: workspace,
            sortOrder: .nameAscending
        )
    }
}


// MARK: - Notes, images and vaults are never lost when saving

@MainActor
final class VaultSaveSafetyTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("DreftSaveSafety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private struct RunningApp {
        let workspace: WorkspaceStore
        let documents: CanvasDocumentRegistry
        let coordinator: WorkspacePersistenceCoordinator
    }

    private func makeVault(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Changes a file the way another app would, with a clearly different date.
    private func editOutsideDreft(_ text: String, at url: URL) throws {
        try write(text, to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path
        )
    }

    private func text(at url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    private func launch(_ vaultURLs: [URL]) -> RunningApp {
        let workspace = WorkspaceStore()
        let documents = CanvasDocumentRegistry()
        workspace.vaults = vaultURLs.map { WorkspaceVault(name: $0.lastPathComponent, path: $0.path) }
        workspace.activeVaultID = workspace.vaults[0].id
        workspace.writeAccessChecker = { true }
        documents.writeAccessChecker = { true }
        workspace.onCanvasDocumentRemoved = { documents.remove(documentID: $0) }
        workspace.onCanvasDocumentRekeyed = { documents.rekey(documentID: $0, to: $1) }
        let coordinator = WorkspacePersistenceCoordinator(workspace: workspace, documents: documents)
        coordinator.start()
        workspace.loadVaultFromDisk(workspace.vaults[0])
        documents.syncVaultFiles(workspace.files)
        return RunningApp(workspace: workspace, documents: documents, coordinator: coordinator)
    }

    func testEditedNoteIsSaved() throws {
        let vault = try makeVault("V")
        let note = vault.appendingPathComponent("A.md")
        try write("one", to: note)
        let app = launch([vault])
        app.workspace.updateNoteContent(for: "A.md", content: "two")
        app.coordinator.flushPendingChanges()
        XCTAssertEqual(text(at: note), "two")

        // A second edit of the same note saves too, without creating a second copy.
        app.workspace.updateNoteContent(for: "A.md", content: "three")
        app.coordinator.flushPendingChanges()
        XCTAssertEqual(text(at: note), "three")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { $0.hasSuffix(".md") }, ["A.md"])
        XCTAssertNil(app.workspace.vaultAlert)
    }

    func testNewNoteCanBeEditedWithoutMakingACopy() throws {
        let vault = try makeVault("V")
        try write("x", to: vault.appendingPathComponent("A.md"))
        let app = launch([vault])
        let entry = try XCTUnwrap(app.workspace.createNote(named: "Fresh", autoNavigate: false, content: "start"))
        app.workspace.updateNoteContent(for: entry.id, content: "start and more")
        app.coordinator.flushPendingChanges()
        XCTAssertEqual(text(at: vault.appendingPathComponent(entry.relativePath)), "start and more")
        let notes = try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { $0.hasSuffix(".md") }
        XCTAssertEqual(notes.sorted(), ["A.md", "Fresh.md"])
    }

    func testUnreadableNoteIsNeverEmptied() throws {
        let vault = try makeVault("V")
        let note = vault.appendingPathComponent("Old.md")
        let original = try XCTUnwrap("Caf\u{e9} chapter one".data(using: .isoLatin1))
        try original.write(to: note)
        let app = launch([vault])
        app.coordinator.flushPendingChanges()
        XCTAssertEqual(try Data(contentsOf: note), original)

        // Even typing into it must not replace the file Dreft could not read.
        app.workspace.updateNoteContent(for: "Old.md", content: "typed over")
        app.coordinator.flushPendingChanges()
        XCTAssertEqual(try Data(contentsOf: note), original)
        XCTAssertEqual(app.workspace.vaultAlert?.title, "Couldn't save note")
    }

    func testNoteChangedOutsideDreftIsNotOverwritten() throws {
        let vault = try makeVault("V")
        let note = vault.appendingPathComponent("A.md")
        try write("old", to: note)
        let app = launch([vault])
        try editOutsideDreft("edited on another device", at: note)
        app.coordinator.flushPendingChanges()
        XCTAssertEqual(text(at: note), "edited on another device")
    }

    func testBothSidesChangedKeepsBothVersions() throws {
        let vault = try makeVault("V")
        let note = vault.appendingPathComponent("A.md")
        try write("old", to: note)
        let app = launch([vault])
        app.workspace.updateNoteContent(for: "A.md", content: "typed in Dreft")
        try editOutsideDreft("edited on another device", at: note)
        app.coordinator.flushPendingChanges()

        XCTAssertEqual(text(at: note), "typed in Dreft")
        let copies = try FileManager.default.contentsOfDirectory(atPath: vault.path)
            .filter { $0.hasPrefix("A (other version") }
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(text(at: vault.appendingPathComponent(copies[0])), "edited on another device")
        XCTAssertEqual(app.workspace.vaultAlert?.title, "Kept both versions")
    }

    func testNoteDeletedOutsideDreftIsNotBroughtBack() throws {
        let vault = try makeVault("V")
        let note = vault.appendingPathComponent("A.md")
        try write("old", to: note)
        try write("keep", to: vault.appendingPathComponent("B.md"))
        let app = launch([vault])
        try FileManager.default.removeItem(at: note)
        app.workspace.flushNotesForGraph()
        app.coordinator.flushPendingChanges()
        XCTAssertFalse(FileManager.default.fileExists(atPath: note.path))
    }

    func testGraphFlushDoesNotOverwriteOutsideChanges() throws {
        let vault = try makeVault("V")
        let note = vault.appendingPathComponent("A.md")
        try write("old", to: note)
        let app = launch([vault])
        try editOutsideDreft("newer text", at: note)
        app.workspace.flushNotesForGraph()
        XCTAssertEqual(text(at: note), "newer text")
    }

    func testImageUsedOnlyInANoteIsKept() throws {
        let vault = try makeVault("V")
        try write("hello", to: vault.appendingPathComponent("A.md"))
        let app = launch([vault])
        let canvas = try XCTUnwrap(app.workspace.createCanvas(autoNavigate: false))
        let imagePath = try VaultFilesystem.saveCanvasImage(
            data: Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]), vaultURL: vault, suggestedName: "map"
        )
        let unusedPath = try VaultFilesystem.saveCanvasImage(
            data: Data([0x89, 0x50, 0x4E, 0x47, 9, 9, 9]), vaultURL: vault, suggestedName: "unused"
        )
        app.workspace.updateNoteContent(for: "A.md", content: "hello ![[\(imagePath)]]")
        app.coordinator.flushPendingChanges()
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(imagePath).path))

        // Later saves, with the note already on disk, keep it as well.
        VaultFilesystem.pruneOrphanedCanvasAssets(vaultURL: vault)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(imagePath).path))

        // An image nothing uses leaves the assets folder, but goes to the trash, not away.
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(unusedPath).path))
        let trash = vault.appendingPathComponent(VaultFilesystem.trashFolder)
        let trashed = FileManager.default.enumerator(at: trash, includingPropertiesForKeys: nil)?
            .compactMap { ($0 as? URL)?.lastPathComponent } ?? []
        XCTAssertTrue(trashed.contains((unusedPath as NSString).lastPathComponent))
        _ = canvas
    }

    func testRemovingTheOpenVaultDoesNotMixVaults() throws {
        let a = try makeVault("A")
        let b = try makeVault("B")
        try write("A welcome", to: a.appendingPathComponent("Welcome.md"))
        try write("A secret", to: a.appendingPathComponent("OnlyInA.md"))
        try write("B welcome", to: b.appendingPathComponent("Welcome.md"))
        let app = launch([a, b])
        let removedID = app.workspace.vaults[0].id

        app.workspace.updateNoteContent(for: "Welcome.md", content: "A welcome, edited")
        app.workspace.removeVault(removedID)
        app.coordinator.flushPendingChanges()

        XCTAssertEqual(app.workspace.vaults.map(\.name), ["B"])
        XCTAssertEqual(app.workspace.activeVault?.name, "B")
        XCTAssertEqual(app.workspace.files.map(\.id), ["Welcome.md"])
        XCTAssertEqual(text(at: b.appendingPathComponent("Welcome.md")), "B welcome")
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.appendingPathComponent("OnlyInA.md").path))
        // The removed vault keeps its own files, including the last edit.
        XCTAssertEqual(text(at: a.appendingPathComponent("Welcome.md")), "A welcome, edited")
        XCTAssertEqual(text(at: a.appendingPathComponent("OnlyInA.md")), "A secret")
    }
}

// MARK: - Subscription rules

final class SubscriptionRuleTests: XCTestCase {
    private let day: TimeInterval = 60 * 60 * 24

    func testOnlyInstallsBeforeTheSubscriptionAreGrandfathered() {
        #if os(macOS)
        XCTAssertTrue(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "1.0"))
        XCTAssertTrue(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "1.0.1"))
        XCTAssertFalse(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "1.2.0"))
        XCTAssertFalse(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "1.2.1"))
        #else
        // On iPhone and iPad Apple reports the build number.
        XCTAssertTrue(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "1"))
        XCTAssertTrue(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "2"))
        XCTAssertFalse(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "3"))
        XCTAssertFalse(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "4"))
        #endif
        XCTAssertFalse(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: ""))
        XCTAssertFalse(StoreConstants.isBeforeFirstPaidRelease(originalAppVersion: "beta"))
    }

    func testOfflineRenewalGrace() {
        let now = Date()
        let verified = EntitlementCache.Snapshot(accessState: .fullAccess, lastVerified: now.addingTimeInterval(-2 * day))
        func allowed(expiredAt: Date?, offline: Bool, snapshot: EntitlementCache.Snapshot?) -> Bool {
            EntitlementCache.shouldAllowOfflineRenewalGrace(
                expiredAt: expiredAt, isOffline: offline, trusted: snapshot, now: now
            )
        }
        // Offline, paid period ended yesterday: keep editing.
        XCTAssertTrue(allowed(expiredAt: now.addingTimeInterval(-day), offline: true, snapshot: verified))
        // Online: Apple's answer is final.
        XCTAssertFalse(allowed(expiredAt: now.addingTimeInterval(-day), offline: false, snapshot: verified))
        // Refunded or revoked: never.
        XCTAssertFalse(allowed(expiredAt: nil, offline: true, snapshot: verified))
        // More than 7 days past the paid period: no.
        XCTAssertFalse(allowed(expiredAt: now.addingTimeInterval(-8 * day), offline: true, snapshot: verified))
        // Device has not verified access in the last 7 days, or never had it: no.
        let stale = EntitlementCache.Snapshot(accessState: .fullAccess, lastVerified: now.addingTimeInterval(-8 * day))
        XCTAssertFalse(allowed(expiredAt: now.addingTimeInterval(-day), offline: true, snapshot: stale))
        let locked = EntitlementCache.Snapshot(accessState: .locked, lastVerified: now)
        XCTAssertFalse(allowed(expiredAt: now.addingTimeInterval(-day), offline: true, snapshot: locked))
        XCTAssertFalse(allowed(expiredAt: now.addingTimeInterval(-day), offline: true, snapshot: nil))
    }
}
