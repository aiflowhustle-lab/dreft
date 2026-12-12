import Foundation

enum StoreConstants {
    static let subscriptionGroupName = "Dreft Pro"

    static let yearlyProductID = "com.aiflowhustle.dreft.pro.yearly"
    static let monthlyProductID = "com.aiflowhustle.dreft.pro.monthly"

    static let allProductIDs: [String] = [yearlyProductID, monthlyProductID]

    /// Dreft became a subscription app in version 1.2.0, which shipped as build 3.
    /// People who first downloaded an earlier version keep full access for free.
    static let firstPaidVersion = "1.2.0"
    static let firstPaidBuild = "3"

    /// `originalAppVersion` comes from Apple's receipt for a real App Store install:
    /// the build number on iPhone and iPad, the version number on Mac.
    static func isBeforeFirstPaidRelease(originalAppVersion: String) -> Bool {
        let value = originalAppVersion.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, value.allSatisfy({ $0.isNumber || $0 == "." }) else { return false }
        #if os(macOS)
        return AppInfo.isVersion(value, lessThan: firstPaidVersion)
        #else
        return AppInfo.isVersion(value, lessThan: firstPaidBuild)
        #endif
    }

    static let privacyPolicyURL = URL(
        string: "https://lavish-birthday-3cc.notion.site/Dreft-Privacy-Policy-39e2796a245380869bb7f48509695d5e"
    )!

    static let termsOfUseURL = URL(
        string: "https://lavish-birthday-3cc.notion.site/Dreft-Terms-of-Service-3ab2796a2453808d905fdf00abb30809"
    )!

    static let manageSubscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!
}
