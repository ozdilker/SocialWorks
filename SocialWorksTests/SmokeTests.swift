import Foundation
import Testing
@testable import SocialWorks

@MainActor @Suite struct SmokeTests {
    @Test func productIDsUseBundlePrefix() {
        #expect(SubscriptionStore.productIDs.allSatisfy { $0.hasPrefix("com.ilkerozdemir.socialworks.") })
    }

    /// Uygulamadaki ürün kimlikleri yerel StoreKit dosyasındakilerle aynı olmalı.
    /// (SKTestSession komut satırından çalışmadığı için dosya doğrudan okunur; satın alma Xcode'dan denenir.)
    @Test func planIDsMatchStoreKitFile() throws {
        struct File: Decodable {
            struct Group: Decodable { let subscriptions: [Plan] }
            struct Plan: Decodable { let productID: String }
            let subscriptionGroups: [Group]
        }
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "SocialWorks", withExtension: "storekit"))
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        #expect(file.subscriptionGroups.count == 1)
        #expect(Set(file.subscriptionGroups[0].subscriptions.map(\.productID)) == Set(SubscriptionStore.productIDs))
    }

    @Test func planNames() {
        #expect(SubscriptionStore.planName("com.ilkerozdemir.socialworks.pro.yearly") == "Pro")
        #expect(SubscriptionStore.planName("com.ilkerozdemir.socialworks.creator.monthly") == "Creator")
        #expect(SubscriptionStore.planName("internal.owner") == "Sahip erişimi")
    }
}

private final class BundleToken {}
