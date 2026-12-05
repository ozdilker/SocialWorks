import Testing
@testable import SocialWorks

@Suite struct SmokeTests {
    @Test func productIDsUseBundlePrefix() {
        #expect(SubscriptionStore.productIDs.allSatisfy { $0.hasPrefix("com.ilkerozdemir.socialworks.") })
    }
}
