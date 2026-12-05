import Foundation
import StoreKit
import Observation

/// Abonelik durumu (StoreKit 2). Sunucu da App Store Server API ile ayrıca doğrular.
@MainActor @Observable
final class SubscriptionStore {
    /// App Store Connect'te açılacak abonelik grubu ve ürünler (henüz oluşturulmadı).
    static let groupID = "socialworks.subscriptions"
    static let productIDs = [
        "com.ilkerozdemir.socialworks.creator.monthly",
        "com.ilkerozdemir.socialworks.creator.yearly",
        "com.ilkerozdemir.socialworks.pro.monthly",
        "com.ilkerozdemir.socialworks.pro.yearly",
    ]

    private(set) var isSubscribed = false
    private(set) var activeProductID: String?
    private var updates: Task<Void, Never>?

    func start() async {
        if updates == nil {
            updates = Task { [weak self] in
                for await result in Transaction.updates {
                    if case .verified(let t) = result { await t.finish() }
                    await self?.refresh()
                }
            }
        }
        await refresh()
    }

    func refresh() async {
        var active: String?
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productType == .autoRenewable, t.revocationDate == nil {
                active = t.productID
            }
        }
        activeProductID = active
        isSubscribed = active != nil
    }
}
