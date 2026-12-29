import Foundation
import StoreKit
import Observation

/// App Store abonelikleri (StoreKit 2). Kimin abone olduğuna sunucu karar verir: imzalı işlemler oraya bildirilir,
/// uygulama `BackendStore.subscription` değerini gösterir.
@MainActor @Observable
final class SubscriptionStore {
    /// App Store Connect'te açılacak ürünler (henüz oluşturulmadı). Aynı kimlikler Config/SocialWorks.storekit
    /// dosyasında ve veritabanındaki plan_limits tablosunda da bulunur.
    static let productIDs = [
        "com.ilkerozdemir.socialworks.creator.monthly",
        "com.ilkerozdemir.socialworks.creator.yearly",
        "com.ilkerozdemir.socialworks.pro.monthly",
        "com.ilkerozdemir.socialworks.pro.yearly",
    ]

    private var updates: Task<Void, Never>?
    /// Bu açılışta sunucuya bildirilen işlemler; her eşitlemede yeniden gönderilmesin.
    private var reported: Set<String> = []

    func start(_ backend: BackendStore) async {
        if updates == nil {
            updates = Task { [weak self] in
                for await result in Transaction.updates {
                    if case .verified(let t) = result { await t.finish() }
                    try? await self?.report(to: backend)
                }
            }
        }
        try? await report(to: backend)
    }

    /// Cihazdaki etkin abonelikleri sunucuya bildirir. Giriş yapılmamışsa girişten sonra yeniden çağrılır.
    func report(to backend: BackendStore) async throws {
        guard let user = backend.session?.userID else { return }
        var signed: [String] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productType == .autoRenewable { signed.append(result.jwsRepresentation) }
        }
        let new = signed.filter { !reported.contains("\(user)\($0)") }
        guard !new.isEmpty else { return }
        try await backend.verify(transactions: new)
        reported.formUnion(new.map { "\(user)\($0)" })
    }

    static func planName(_ productID: String) -> String {
        if productID.hasPrefix("internal.") { return "Sahip erişimi" }
        return productID.contains(".pro.") ? "Pro" : "Creator"
    }
}
