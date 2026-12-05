import SwiftUI
import StoreKit
import SWAI

struct SettingsView: View {
    @Environment(SubscriptionStore.self) private var store
    @State private var aiStatus = "Kontrol ediliyor…"
    @State private var showPaywall = false

    var body: some View {
        Form {
            SwiftUI.Section("Abonelik") {
                LabeledContent("Durum", value: store.isSubscribed ? "Aktif" : "Yok")
                Button("Planları gör") { showPaywall = true }
            }
            SwiftUI.Section("Yapay zeka") {
                LabeledContent("Apple Intelligence", value: aiStatus)
                Text("Gemini ve OpenAI anahtarları ileride buradan eklenecek; anahtarlar yalnızca bu cihazın anahtar zincirinde saklanır.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Ayarlar")
        .task {
            switch await AppleIntelligenceProvider().availability() {
            case .success: aiStatus = "Hazır"
            case .failure(let e): aiStatus = e.localizedDescription
            }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }
}

/// Apple'ın hazır abonelik ekranı: fiyat, süre, yenileme ve Geri Yükle düğmesi App Store kurallarına uygun gelir.
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SubscriptionStoreView(productIDs: SubscriptionStore.productIDs) {
            VStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up").font(.largeTitle)
                Text("SocialWorks Pro").font(.title.bold())
                Text("Tüm hesaplarına tek yerden, tek dokunuşla paylaş.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            .padding()
        }
        .storeButton(.visible, for: .restorePurchases)
        .subscriptionStorePolicyDestination(url: URL(string: "https://example.com/privacy")!, for: .privacyPolicy)
        .subscriptionStorePolicyDestination(url: URL(string: "https://example.com/terms")!, for: .termsOfService)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
        }
        .frame(minWidth: 420, minHeight: 520)
    }
}
