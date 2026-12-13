# Dreft — context for Claude Code

Dreft is a SwiftUI app (iOS, iPadOS, macOS) for writers and worldbuilders: infinite canvas
(note/image cards + edges), Markdown notes with [[wikilinks]], a force-directed graph, and
Obsidian-style vaults (a real folder on disk). Monetized with the "Dreft Pro" StoreKit 2
subscription (`com.aiflowhustle.dreft.pro.monthly` / `.yearly`).

- Source: `Dreft/` (~45k lines). Tests: `DreftTests/`. StoreKit config: `DreftStore.storekit`.
- Key files: `Store/WorkspaceStore.swift`, `Store/CanvasStore.swift`, `Store/WorkspacePersistence.swift`
  (debounced saving), `Store/VaultFilesystem.swift` (all disk I/O), `Store/Monetization/*`
  (entitlements/paywall), `Views/Canvas/InfiniteCanvasView.swift`, `Views/Shell/NoteBodyTextView.swift`.
- Full review with all findings: https://claude.ai/artifact/6FFEcfVXpdreLhDTgmWpUa

## Working rules
- Build and run `DreftTests` after every change. Keep changes small and reviewable.
- Never break existing subscribers: purchase / restore / renewal in `StoreManager` must keep working.
- Never lose user data: vault files are the user's notes. Prefer moving to trash over deleting.
- The owner is not a developer: explain changes in plain words.

## Already done (Dec 12, 2026, edited from the Claude app — NOT yet compiled or committed)
Last commit on GitHub is `ac59996` (Jul 31). The working tree also has ~3 weeks of the owner's
own uncommitted work (Character Builder, spotlight tour, starter pack, image flip/corner life).
First job: build, fix any compile errors in the files below, run tests, then commit in two commits
(owner's August work first, then these review fixes).

1. Legacy-user check — `EntitlementManager.resolveLegacyAccess()`: removed the
   `AppTransaction.originalAppVersion < "1.2.0"` check (on iOS that value is the BUILD number, and
   "1.0" in sandbox/TestFlight, so new users could get Pro free). `StoreConstants.firstPaidVersion`
   removed. Users ALREADY flagged legacy keep Pro (owner's decision). The Keychain copy is the trusted
   flag; on macOS a UserDefaults-only flag is ignored and cleared (can be set with `defaults write`).
2. Delete — `SidebarView` now asks for confirmation; `VaultFilesystem.delete` moves items to
   `<vault>/.dreft/trash/<timestamp>/…` (auto-purged after 30 days) instead of `removeItem`.
   `referencedCanvasAssetPaths` keeps images used by trashed canvases. `WorkspaceStore.deleteFile`
   now moves only the top item (folder children go with it) — fixes child-after-folder failures.
3. 7-day offline grace — `StoreManager.latestSubscriptionRecord()` (active / inactive / noRecord).
   Grace now applies only on `.noRecord`, using a Keychain snapshot (`EntitlementCache.loadTrusted()`).
   Expired or refunded subscriptions lose access immediately.
4. Stale bookmarks — `VaultSecurityAccess` re-creates stale security-scoped bookmarks;
   `WorkspaceStore.saveRefreshedBookmarks()` saves them (and the new path) on launch.
5. iOS background save — `WorkspacePersistence.flushPendingChanges()` wrapped in `beginBackgroundTask`.

Files touched: EntitlementManager, EntitlementCache, StoreManager, StoreConstants, VaultFilesystem,
WorkspaceStore, WorkspacePersistence, SidebarView, VaultSecurityAccess.

## Safety update (Dec 12, 2026, branch `claude/project-thread-xzdgci`, 88 tests pass)
1. Notes are saved only when edited (`markAllCanvasesDirty` replaced the old "rewrite everything on exit").
   `VaultFilesystem.writeNoteSafely` never replaces an unreadable file or one changed outside Dreft; if both
   sides changed, the other version is kept as `Name (other version <date>).md`. `WorkspaceFileEntry.modifiedAt`
   must stay equal to the file's date on disk (it is how outside changes are detected).
2. Images used in plain notes count as in use; unused images go to `.dreft/trash` instead of being deleted.
3. `removeVault` switches away first; `WorkspaceStore.loadedVaultID` stops cross-vault writes.
4. Offline at renewal: 7-day grace when offline and not refunded (`shouldAllowOfflineRenewalGrace`).
5. Grandfathering restored for real App Store installs only (`StoreManager.productionOriginalAppVersion`,
   `StoreConstants.isBeforeFirstPaidRelease`: iOS build < 3, Mac version < 1.2.0). Cannot be tested in TestFlight.
Still open from the health check: typing lost during a rescan, Obsidian canvases rewritten, canvas undo
reverting note text, links not updated on rename.

## Image resizing in notes (Dec 12, 2026, branch `claude/note-image-resize`, built on the safety update)
Tap/click an image in the note editor, drag the corner handle. The width is stored Obsidian-style in the
note text (`![[map.png|300]]`); dragging back to full width removes it. Helpers: `NoteCardEmbedSupport.
settingImageWidth` / `imageWidth(fromAlias:)`, `NoteImageResizeMath`, `NoteImageResizeGeometry`, overlay and
gestures in `NoteEditingUITextView` / `NoteEditingNSTextView`, saved by `Coordinator.commitImageResize`.
Widths apply in the note editor only; on canvas cards images still fit the card. The drag itself has not
been tried by hand (iPad or Mac); only drawing, outline position and the saved text are tested.

## Next, in order
1. **Save pipeline off the main thread (biggest perf win).** Each save (0.5 s after an edit, on
   `@MainActor`) re-reads/decodes every dirty canvas (`CanvasDocumentFormat.shouldOverwriteExistingFile`),
   pretty-prints JSON, then `pruneOrphanedCanvasAssets` decodes EVERY `.canvas` in the vault twice.
   Plan: an `actor VaultWriter` that takes value snapshots; prune only on launch / vault close /
   image-card removal using an in-memory referenced-asset set; overwrite check from in-memory state.
2. "Recently Deleted" screen with Restore (reads `.dreft/trash`).
3. External-edit protection: compare on-disk modification date before writing (conflict copy if
   changed); `NSFileCoordinator` / `NSFilePresenter` on iOS (watcher is a no-op on iOS today).
4. Typing performance: note bodies live in `WorkspaceStore.files`, so each keystroke invalidates every
   view reading `files`; move bodies to a per-note store, `[id: index]` lookup, debounce graph-link updates.
5. Later: lazy note loading, undo memory cap (50 full snapshots incl. linked note bodies), split the
   4k-line views, `os.Logger` + MetricKit, real onboarding/paywall analytics (currently NoOp),
   String Catalog localization, VoiceOver pass, add `3B52.1` file-timestamp reason to PrivacyInfo.

## Test checklist before shipping
- Fresh TestFlight install → paywall on first edit. Sandbox purchase unlocks. Reinstall + Restore works.
- Let a sandbox monthly sub expire (~5 min) → editing locks immediately.
- Delete a note and a folder with images → they appear in `<vault>/.dreft/trash/`; other canvases keep images.
- iPad: type, swipe the app away immediately, reopen → text is saved.
