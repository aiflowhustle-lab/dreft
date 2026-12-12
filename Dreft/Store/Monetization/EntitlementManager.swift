import Foundation
import StoreKit

@MainActor
@Observable
final class EntitlementManager {
    private(set) var accessState: DreftAccessState = .locked
    private(set) var isLegacyUser = false
    private(set) var isRefreshing = false

    var showPaywall = false
    private(set) var paywallTrigger: PaywallTrigger = .editBlocked
    private(set) var paywallContext: String?

    /// Create, edit, rename, move, delete, new vault, etc. Locked users may read/browse/export only.
    var canWrite: Bool { accessState == .fullAccess }

    var isLocked: Bool { accessState == .locked }

    var isReadOnly: Bool { accessState == .readOnly }

    private let storeManager: StoreManager

    init(storeManager: StoreManager) {
        self.storeManager = storeManager
        if EntitlementCache.isLegacyUser {
            isLegacyUser = true
            accessState = .fullAccess
        } else if let cached = EntitlementCache.load() {
            accessState = cached.accessState
        }
    }

    func configure() async {
        storeManager.startListening { [weak self] in
            await self?.refresh()
        }
        await storeManager.loadProducts()
        await refresh()
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }

        if await hydrateLegacyFromKeychainIfNeeded() {
            accessState = .fullAccess
            EntitlementCache.save(.fullAccess)
            return
        }

        if await resolveLegacyAccess() {
            accessState = .fullAccess
            EntitlementCache.save(.fullAccess)
            return
        }

        if await storeManager.hasActiveSubscription() {
            EntitlementCache.markEverSubscribed()
            accessState = .fullAccess
            EntitlementCache.save(.fullAccess)
            await storeManager.refreshActiveSubscription()
            return
        }

        switch await storeManager.latestSubscriptionRecord() {
        case .active:
            // Seen by `Transaction.latest` but not yet in `currentEntitlements`.
            EntitlementCache.markEverSubscribed()
            accessState = .fullAccess
            EntitlementCache.save(.fullAccess)
            await storeManager.refreshActiveSubscription()
            return
        case .noRecord:
            // StoreKit has nothing for this device yet (e.g. reinstall before sync, or
            // offline on first launch). Keep the last *verified* full access for up to
            // 7 days, read from the Keychain so it can't be faked via UserDefaults.
            let trusted = await Task.detached(priority: .utility) {
                EntitlementCache.loadTrusted()
            }.value
            if let trusted, EntitlementCache.shouldFailOpen(trusted) {
                accessState = .fullAccess
                return
            }
        case .inactive:
            // The subscription ended or was refunded: StoreKit is authoritative, no grace.
            break
        }

        if EntitlementCache.hasEverSubscribed {
            accessState = .readOnly
        } else {
            accessState = .locked
        }
        EntitlementCache.save(accessState)
        await storeManager.refreshActiveSubscription()
    }

    @discardableResult
    func requireWriteAccess(context: String? = nil) -> Bool {
        guard canWrite else {
            presentPaywall(.editBlocked, context: context)
            return false
        }
        return true
    }

    func presentPaywall(_ trigger: PaywallTrigger, context: String? = nil) {
        paywallTrigger = trigger
        let trimmed = context?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        paywallContext = trimmed.isEmpty ? nil : trimmed
        showPaywall = true
    }

    func dismissPaywallPresentation() {
        showPaywall = false
        paywallContext = nil
    }

    func performWrite(_ action: () -> Void) {
        guard requireWriteAccess() else { return }
        action()
    }

    func handlePurchaseCompleted() async {
        await refresh()
        if accessState == .fullAccess {
            dismissPaywallPresentation()
        }
    }

    /// Grandfathered access only. Users already marked as legacy keep Pro;
    /// no NEW user can become legacy.
    ///
    /// The old `AppTransaction.originalAppVersion < firstPaidVersion` check was
    /// removed: on iOS/iPadOS that value is the build number (CFBundleVersion),
    /// not the marketing version, and it is always "1.0" in sandbox/TestFlight,
    /// so new installs could be marked legacy and get Pro for free.
    ///
    /// Only reached when the Keychain has no legacy flag (see
    /// `hydrateLegacyFromKeychainIfNeeded`), i.e. the flag exists in UserDefaults only.
    private func resolveLegacyAccess() async -> Bool {
        guard EntitlementCache.isLegacyUser else { return false }
        #if os(macOS)
        // On Mac anyone can set a UserDefaults key with `defaults write`, so a
        // legacy flag without its Keychain copy isn't trusted. Real legacy users
        // always got the Keychain copy when they were marked.
        isLegacyUser = false
        EntitlementCache.persistLegacyUser(false)
        return false
        #else
        // iOS UserDefaults can't be edited by users: trust it and restore the Keychain copy.
        isLegacyUser = true
        EntitlementCache.persistLegacyUser(true)
        return true
        #endif
    }

    /// The Keychain copy is the trusted record of legacy status (it also survives reinstalls).
    private func hydrateLegacyFromKeychainIfNeeded() async -> Bool {
        let legacy = await Task.detached(priority: .utility) {
            EntitlementCache.readLegacyFromKeychain()
        }.value
        guard legacy else { return false }
        isLegacyUser = true
        if !EntitlementCache.isLegacyUser {
            EntitlementCache.persistLegacyUser(true)
        }
        return true
    }
}
