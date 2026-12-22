import SwiftUI
import StoreKit
import SWAI

struct SettingsView: View {
    /// macOS Ayarlar penceresinde kendi zeminini çizer; ana pencerede zemin zaten var.
    var isSettingsWindow = false
    @Environment(SubscriptionStore.self) private var store
    @State private var aiStatus = "Kontrol ediliyor…"
    @State private var showPaywall = false

    @Environment(BackendStore.self) private var backend
    @State private var showSignIn = false

    var body: some View {
        PaperPage(title: "Ayarlar", subtitle: "Tema, oturum, abonelik") {} content: {
            PaperPanel(title: "Tema", symbol: "paintpalette") { ThemePicker() }
            PaperPanel(title: "Oturum", symbol: "person.crop.circle") {
                row("Durum", backend.isSignedIn ? "Giriş yapıldı" : "Giriş yapılmadı")
                if backend.isSignedIn {
                    Button("Çıkış yap") { Task { await backend.signOut() } }.buttonStyle(PaperButtonStyle(prominent: true))
                } else {
                    Text("Müşteri sayfaları ve taslaklar girişsiz çalışır. Hesap bağlamak için giriş gerekir.")
                        .font(.footnote).foregroundStyle(Paper.inkSoft)
                    Button("Giriş yap") { showSignIn = true }.buttonStyle(PaperButtonStyle(prominent: true))
                }
            }
            PaperPanel(title: "Abonelik", symbol: "creditcard") {
                row("Durum", store.isSubscribed ? "Aktif" : "Yok")
                Button("Planları gör") { showPaywall = true }.buttonStyle(PaperButtonStyle(prominent: true))
            }
            PaperPanel(title: "Yapay zeka", symbol: "sparkles") {
                row("Apple Intelligence", aiStatus)
                Text("Gemini ve OpenAI anahtarları ileride buradan eklenecek; anahtarlar yalnızca bu cihazın anahtar zincirinde saklanır.")
                    .font(.footnote).foregroundStyle(Paper.inkSoft)
            }
        }
        #if os(macOS)
        .background { PaperLandscape(calm: true).ignoresSafeArea().opacity(isSettingsWindow ? 1 : 0) }
        #endif
        .task {
            switch await AppleIntelligenceProvider().availability() {
            case .success: aiStatus = "Hazır"
            case .failure(let e): aiStatus = e.localizedDescription
            }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .sheet(isPresented: $showSignIn) { SignInView() }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title, value: value).foregroundStyle(Paper.ink)
    }
}

/// Temaların küçük manzaralı önizlemeleri.
private struct ThemePicker: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(AppTheme.allCases) { theme in
                let isSelected = ThemeStore.shared.theme == theme
                Button { ThemeStore.shared.theme = theme } label: {
                    VStack(spacing: 8) {
                        PaperLandscape(theme: theme)
                            .frame(width: 330, height: 480).scaleEffect(0.28).frame(width: 92, height: 134)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(isSelected ? Paper.accent : Paper.track, lineWidth: isSelected ? 3 : 1)
                            }
                        Label(theme.name, systemImage: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.footnote.weight(isSelected ? .semibold : .regular)).labelIconToTitleSpacing(4)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Paper.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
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
                Text("Tüm müşterilerinin hesaplarını tek yerden yönet.")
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
