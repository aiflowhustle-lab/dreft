import Foundation
import Security

/// Persists entitlement state for fail-open offline behavior and legacy-user detection.
enum EntitlementCache {
    private static let accessStateKey = "dreft.entitlement.accessState"
    private static let lastVerifiedKey = "dreft.entitlement.lastVerified"
    private static let everSubscribedKey = "dreft.entitlement.everSubscribed"
    private static let legacyUserKey = "dreft.entitlement.legacyUser"
    private static let keychainLegacyKey = "com.aiflowhustle.dreft.legacyUser"

    struct Snapshot: Codable {
        var accessState: DreftAccessState
        var lastVerified: Date
    }

    static var isLegacyUser: Bool {
        UserDefaults.standard.bool(forKey: legacyUserKey)
    }

    static var hasEverSubscribed: Bool {
        UserDefaults.standard.bool(forKey: everSubscribedKey)
    }

    static func markEverSubscribed() {
        UserDefaults.standard.set(true, forKey: everSubscribedKey)
    }

    private static let legacyCheckDoneKey = "dreft.entitlement.legacyCheckDone"

    /// True once Apple's receipt has been read and this install is known NOT to be
    /// from before the subscription, so the question is not asked again.
    static var legacyCheckCompleted: Bool {
        UserDefaults.standard.bool(forKey: legacyCheckDoneKey)
    }

    static func markLegacyCheckCompleted() {
        UserDefaults.standard.set(true, forKey: legacyCheckDoneKey)
    }

    /// The offline allowance: how long past the last verified check access is kept.
    static let offlineGracePeriod: TimeInterval = 60 * 60 * 24 * 7

    static func persistLegacyUser(_ isLegacy: Bool) {
        UserDefaults.standard.set(isLegacy, forKey: legacyUserKey)
        if isLegacy {
            Task.detached(priority: .utility) {
                writeLegacyToKeychain(true)
            }
        }
    }

    private static let keychainSnapshotKey = "com.aiflowhustle.dreft.accessSnapshot"

    /// UserDefaults copy: only used to pick the first screen at launch (fast, no Keychain I/O).
    /// Keychain copy: the trusted one, used for the offline grace decision.
    static func save(_ accessState: DreftAccessState) {
        let now = Date()
        UserDefaults.standard.set(accessState.rawValue, forKey: accessStateKey)
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastVerifiedKey)
        let snapshot = Snapshot(accessState: accessState, lastVerified: now)
        if let data = try? JSONEncoder().encode(snapshot) {
            Task.detached(priority: .utility) {
                writeKeychain(account: keychainSnapshotKey, data: data)
            }
        }
    }

    /// Keychain read — call off the main actor.
    static func loadTrusted() -> Snapshot? {
        guard let data = readKeychain(account: keychainSnapshotKey) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func load() -> Snapshot? {
        guard let raw = UserDefaults.standard.string(forKey: accessStateKey),
              let state = DreftAccessState(rawValue: raw) else { return nil }
        let timestamp = UserDefaults.standard.double(forKey: lastVerifiedKey)
        let date = timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : .distantPast
        return Snapshot(accessState: state, lastVerified: date)
    }

    /// Preserve last known full access for up to 7 days when StoreKit has no record yet.
    static func shouldFailOpen(_ snapshot: Snapshot) -> Bool {
        guard snapshot.accessState == .fullAccess else { return false }
        return Date().timeIntervalSince(snapshot.lastVerified) < offlineGracePeriod
    }

    /// A subscriber who is offline when their plan renews keeps editing for up to 7 days
    /// after the paid period ended, as long as this device verified full access recently.
    /// Refunded subscriptions (`expiredAt == nil`) and devices that are online never qualify.
    static func shouldAllowOfflineRenewalGrace(
        expiredAt: Date?,
        isOffline: Bool,
        trusted: Snapshot?,
        now: Date = Date()
    ) -> Bool {
        guard isOffline, let expiredAt, let trusted, trusted.accessState == .fullAccess else { return false }
        let sinceExpiry = now.timeIntervalSince(expiredAt)
        let sinceVerified = now.timeIntervalSince(trusted.lastVerified)
        return sinceExpiry >= 0 && sinceExpiry < offlineGracePeriod && sinceVerified < offlineGracePeriod
    }

    /// Keychain read — call off the main actor to avoid launch-time I/O warnings.
    static func readLegacyFromKeychain() -> Bool {
        guard let data = readKeychain(account: keychainLegacyKey),
              let value = String(data: data, encoding: .utf8) else { return false }
        return value == "1"
    }

    private static func writeLegacyToKeychain(_ isLegacy: Bool) {
        if isLegacy {
            writeKeychain(account: keychainLegacyKey, data: Data("1".utf8))
        } else {
            deleteKeychain(account: keychainLegacyKey)
        }
    }

    // MARK: - Keychain helpers (same item shape as the original legacy flag)

    private static func readKeychain(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    private static func writeKeychain(account: String, data: Data) {
        deleteKeychain(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func deleteKeychain(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
