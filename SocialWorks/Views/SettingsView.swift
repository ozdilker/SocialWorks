import SwiftUI
import StoreKit
import SWAI
import SWCore
import SwiftData
import AuthenticationServices

struct SettingsView: View {
    /// macOS Ayarlar penceresinde kendi zeminini çizer; ana pencerede zemin zaten var.
    var isSettingsWindow = false
    @State private var aiStatus = "Kontrol ediliyor…"
    @State private var showPaywall = false

    @Environment(BackendStore.self) private var backend
    @State private var showSignIn = false
    @State private var showDeleteAccount = false
    @State private var showPrivacy = false
    /// Planlar girişten sonra açılır: abonelik SocialWorks hesabına bağlanır.
    @State private var opensPaywallAfterSignIn = false

    var body: some View {
        PaperPage(title: "Ayarlar", subtitle: "Tema, oturum, abonelik") {} content: {
            PaperPanel(title: "Tema", symbol: "paintpalette") { ThemePicker() }
            PaperPanel(title: "Oturum", symbol: "person.crop.circle") {
                row("Durum", backend.isSignedIn ? "Giriş yapıldı" : "Giriş yapılmadı")
                if backend.isSignedIn {
                    Button("Çıkış yap") { Task { await backend.signOut() } }.buttonStyle(PaperButtonStyle(prominent: true))
                    Button("Hesabı sil…") { showDeleteAccount = true }.buttonStyle(.plain).foregroundStyle(ClientColor.red.color)
                } else {
                    Text("Müşteri sayfaları ve taslaklar girişsiz çalışır. Hesap bağlamak ve paylaşmak için giriş gerekir.")
                        .font(.footnote).foregroundStyle(Paper.inkSoft)
                    Button("Giriş yap") { showSignIn = true }.buttonStyle(PaperButtonStyle(prominent: true))
                }
            }
            PaperPanel(title: "Abonelik", symbol: "creditcard") {
                if let subscription = backend.subscription, subscription.isActive {
                    row("Paket", SubscriptionStore.planName(subscription.productId))
                    if !subscription.productId.hasPrefix("internal.") {
                        Link("Aboneliği yönet", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
                            .foregroundStyle(Paper.heading)
                    }
                } else {
                    row("Durum", backend.isSignedIn ? "Etkin abonelik yok" : "Giriş yapılmadı")
                    Button("Planları gör") {
                        if backend.isSignedIn { showPaywall = true } else { opensPaywallAfterSignIn = true; showSignIn = true }
                    }
                    .buttonStyle(PaperButtonStyle(prominent: true))
                }
            }
            PaperPanel(title: "Yapay zeka", symbol: "sparkles") {
                row("Apple Intelligence", aiStatus)
                Text("Gemini ve OpenAI anahtarları ileride buradan eklenecek; anahtarlar yalnızca bu cihazın anahtar zincirinde saklanır.")
                    .font(.footnote).foregroundStyle(Paper.inkSoft)
            }
            PaperPanel(title: "Gizlilik", symbol: "hand.raised") {
                Button("Gizlilik politikası") { showPrivacy = true }.buttonStyle(.plain).foregroundStyle(Paper.heading)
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
        .sheet(isPresented: $showSignIn, onDismiss: {
            if opensPaywallAfterSignIn && backend.isSignedIn { showPaywall = true }
            opensPaywallAfterSignIn = false
        }) { SignInView() }
        .sheet(isPresented: $showDeleteAccount) { DeleteAccountView() }
        .sheet(isPresented: $showPrivacy) { PrivacySheet() }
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
    @Environment(BackendStore.self) private var backend
    @Environment(SubscriptionStore.self) private var store
    @State private var errorMessage: String?

    var body: some View {
        SubscriptionStoreView(productIDs: SubscriptionStore.productIDs) {
            VStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up").font(.largeTitle)
                Text("SocialWorks").font(.title.bold())
                Text("Müşterilerinin gönderilerini hazırla, hemen paylaş ya da zamanla. Hepsi tek yerde, her müşteri kendi sayfasında.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            .padding()
        }
        .storeButton(.visible, for: .restorePurchases)
        .subscriptionStorePolicyDestination(for: .privacyPolicy) { PrivacyView() }
        .subscriptionStorePolicyDestination(url: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!, for: .termsOfService)
        // Satın alma, giriş yapılan SocialWorks hesabına bağlanır; sunucu bunu imzalı işlemden okur.
        .inAppPurchaseOptions { _ in backend.session.map { [.appAccountToken($0.userID)] } ?? [] }
        .onInAppPurchaseCompletion { _, result in
            guard case .success(.success(let verification)) = result, case .verified(let transaction) = verification else { return }
            await transaction.finish()
            do {
                try await backend.verify(transactions: [verification.jwsRepresentation])
                dismiss()
            } catch {
                errorMessage = "Satın alma tamamlandı ama sunucuya bildirilemedi: \(error.localizedDescription) Uygulama yeniden açılınca tekrar denenecek."
            }
        }
        .errorAlert($errorMessage)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
        }
        .frame(minWidth: 420, minHeight: 520)
    }
}

/// Hesap silme. Apple ile yeniden doğrulama hem yanlışlıkla silmeyi önler hem de Apple iznini kaldırmayı sağlar.
private struct DeleteAccountView: View {
    @Environment(BackendStore.self) private var backend
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 18) {
            Text("Hesabı sil").font(Paper.title(34)).foregroundStyle(Paper.heading)
            Text("Sunucudaki müşteri sayfaların, hesap bağlantıların ve planlı gönderilerin kalıcı olarak silinir; bu geri alınamaz. Platformlarda paylaşılmış gönderiler ve bu cihazdaki taslaklar kalır.")
                .multilineTextAlignment(.center).foregroundStyle(Paper.ink)
            if let subscription = backend.subscription, subscription.isActive, !subscription.productId.hasPrefix("internal.") {
                Text("App Store aboneliğin kendiliğinden bitmez.").font(.callout).foregroundStyle(Paper.ink)
                Link("Aboneliği iptal et", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
            }
            Text("Silmek için Apple ile doğrula:").font(.callout).foregroundStyle(Paper.inkSoft)
            SignInWithAppleButton(.continue) { _ in } onCompletion: { result in
                guard case .success(let authorization) = result else { return }
                let code = (authorization.credential as? ASAuthorizationAppleIDCredential)?.authorizationCode
                delete(code.map { String(decoding: $0, as: UTF8.self) })
            }
            .frame(width: 260, height: 46)
            .disabled(isWorking)
            if isWorking { ProgressView() }
            if let errorMessage { Text(errorMessage).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center) }
            Button("Vazgeç") { dismiss() }.buttonStyle(.plain).foregroundStyle(Paper.heading).disabled(isWorking)
        }
        .padding(28)
        .paperCard(padding: 0)
        .padding(24)
        .frame(maxWidth: 480, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background { PaperLandscape().ignoresSafeArea() }
        .interactiveDismissDisabled(isWorking)
        #if os(macOS)
        .frame(width: 520, height: 560)
        #endif
    }

    private func delete(_ code: String?) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await backend.deleteUser(authorizationCode: code, context: context)
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
