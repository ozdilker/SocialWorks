import AuthenticationServices
import SwiftUI
import SwiftData
import SWConnectors
import SWCore

/// Müşterinin bağlı hesapları ve hesap bağlama.
struct ClientAccountsView: View {
    let client: Client

    private struct PageChoice: Identifiable { let id: String; let options: [PageOption] }

    @Environment(BackendStore.self) private var backend
    @Environment(\.modelContext) private var context
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var connecting: Platform?
    @State private var pendingSignIn: Platform?
    @State private var choice: PageChoice?
    @State private var removing: SocialAccount?
    @State private var errorMessage: String?
    @State private var showPaywall = false

    private var accounts: [SocialAccount] { (client.accounts ?? []).sorted { $0.connectedAt < $1.connectedAt } }

    var body: some View {
        PaperPanel(title: "Bağlı hesaplar", symbol: "link") {
            if accounts.isEmpty { Text("Bu müşteriye henüz hesap bağlanmadı.").foregroundStyle(Paper.inkSoft) }
            ForEach(accounts) { account in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        AccountLabel(account: account)
                        if account.needsReconnect {
                            Text("Bağlantının süresi doldu. Yeniden bağla.").font(.caption).foregroundStyle(ClientColor.red.color)
                        }
                    }
                    Spacer()
                    if account.needsReconnect {
                        Button("Yeniden bağla") { connect(account.platform) }.buttonStyle(PaperButtonStyle(prominent: true))
                            .disabled(connecting != nil || client.isArchived)
                    }
                    Button("Kaldır") { removing = account }.buttonStyle(.plain).foregroundStyle(ClientColor.red.color)
                }
                .foregroundStyle(Paper.ink)
            }
        }
        PaperPanel(title: "Hesap bağla", symbol: "plus.circle") {
            ForEach(Platform.allCases) { platform in
                HStack {
                    Label(platform.displayName, systemImage: platform.symbolName).foregroundStyle(Paper.ink)
                    Spacer()
                    if connecting == platform {
                        ProgressView().controlSize(.small)
                    } else if platform.isAvailable {
                        Button("Bağla") { if backend.isSignedIn { connect(platform) } else { pendingSignIn = platform } }
                            .buttonStyle(PaperButtonStyle(prominent: true))
                            .disabled(connecting != nil || client.isArchived)
                            .accessibilityLabel("\(platform.displayName) hesabı bağla")
                    } else {
                        Text("Yakında").font(.subheadline).foregroundStyle(Paper.inkSoft)
                    }
                }
            }
        }
        .sheet(item: $pendingSignIn) { platform in
            SignInView { connect(platform) }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .confirmationDialog("Hangi Sayfa \(client.name) müşterisine ait?", isPresented: Binding(
            get: { choice != nil }, set: { if !$0 { choice = nil } }), titleVisibility: .visible, presenting: choice) { choice in
            ForEach(choice.options) { page in
                Button(page.name) { run { try await backend.choosePage(choiceID: choice.id, pageID: page.id) } }
            }
        }
        .confirmationDialog("Bağlantı kaldırılsın mı?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { account in
            Button("Kaldır", role: .destructive) { run(syncing: false) { try await backend.disconnect(account, context: context) } }
        } message: { _ in
            Text("Hesap bu müşterinin taslaklarından da çıkarılır.")
        }
        .errorAlert($errorMessage)
    }

    private func connect(_ platform: Platform) {
        connecting = platform
        run {
            defer { connecting = nil }
            let url = try await backend.startConnect(platform, for: client)
            // Özel oturum: tarayıcıda açık kalan başka müşterinin hesabı yanlışlıkla bağlanmasın.
            let callback = try await webAuthentication.authenticate(using: url, callback: .customScheme("socialworks"),
                                                                    preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])
            if case .choosePage(let id) = try ConnectResult(callback: callback) {
                choice = PageChoice(id: id, options: try await backend.pageOptions(choiceID: id))
            }
        }
    }

    private func run(syncing: Bool = true, _ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                if syncing { try await backend.sync(context) }
            } catch ASWebAuthenticationSessionError.canceledLogin {
                // Kullanıcı pencereyi kapattı.
            } catch BackendError.rejected("subscription_required") {
                showPaywall = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
