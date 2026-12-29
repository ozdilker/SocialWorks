import SwiftUI
import SwiftData
import SWCore
import SWAI
import SWConnectors

/// Bir müşterinin gönderisini hazırlar ve paylaşır: medya, metin, hesaplar, plan tarihi, kontrol, yapay zeka önerisi.
/// `post` nil ise yeni taslak oluşturur.
struct ComposerView: View {
    let client: Client
    let post: Post?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(BackendStore.self) private var backend
    /// Kaydedilen taslak; paylaşım başarısız olursa ikinci bir kayıt açılmasın.
    @State private var draft: Post?
    @State private var caption = ""
    @State private var media: [MediaItem] = []
    @State private var isImporting = false
    @State private var kind = PublishKind.feed
    @State private var title = ""
    @State private var privacy = PostPrivacy.public
    @State private var madeForKids = false
    /// Hesaba özel metinler; burada olmayan hesap ortak metni kullanır.
    @State private var overrides: [UUID: String] = [:]
    @State private var brief = ""
    @State private var selected: Set<UUID> = []
    @State private var isPlanned = false
    @State private var plannedAt = Date.now
    @State private var errorMessage: String?
    @State private var progress: String?
    @State private var confirmPublish = false
    @State private var showSignIn = false
    @State private var showPaywall = false
    @State private var suggestions: [String] = []
    @State private var aiMessage: String?
    @State private var isWorking = false

    private let ai: any AIProvider = AppleIntelligenceProvider()

    private var accounts: [SocialAccount] { (client.accounts ?? []).sorted { $0.connectedAt < $1.connectedAt } }
    private var selectedAccounts: [SocialAccount] { accounts.filter { selected.contains($0.id) } }
    private var platforms: [Platform] {
        Platform.allCases.filter { p in selectedAccounts.contains { $0.platform == p } }
    }

    /// Biçim seçimi yalnızca Instagram ve Facebook'ta anlamlı.
    private var hasKinds: Bool { platforms.contains(.instagram) || platforms.contains(.facebook) }
    private var effectiveKind: PublishKind { hasKinds ? kind : .feed }

    private var issues: [PreflightIssue] {
        var seen: Set<String> = []
        return selectedAccounts.flatMap { account in
            Preflight.check(caption: overrides[account.id].flatMap { $0.isEmpty ? nil : $0 } ?? caption, media: media.map(\.info), for: account.platform, kind: effectiveKind, title: title)
                + (account.needsReconnect ? [PreflightIssue(platform: account.platform, severity: .error, message: "Bağlantının süresi doldu. Hesaplar sekmesinden yeniden bağla.")] : [])
        }
        .filter { seen.insert($0.id).inserted }
    }

    private var canPublish: Bool {
        !selectedAccounts.isEmpty && !issues.contains { $0.severity == .error } && !isImporting && progress == nil
            && (!isPlanned || plannedAt > .now)
    }

    var body: some View {
        NavigationStack {
            form
                .disabled(progress != nil)
                .navigationTitle(post == nil ? "Yeni gönderi" : "Gönderiyi düzenle")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() }.disabled(progress != nil) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Taslağı kaydet") { if save() != nil { dismiss() } }.disabled(progress != nil || isImporting)
                    }
                }
                .safeAreaInset(edge: .bottom) { publishBar }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 720)
        #endif
        .interactiveDismissDisabled(progress != nil)
        .onAppear(perform: load)
        .errorAlert($errorMessage)
        .sheet(isPresented: $showSignIn) { SignInView() }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .confirmationDialog("\(client.name) için şimdi paylaşılsın mı?", isPresented: $confirmPublish, titleVisibility: .visible) {
            Button("Şimdi paylaş") { publish(at: nil) }
        } message: {
            Text(selectedAccounts.map { "\($0.platform.displayName) \($0.handle.isEmpty ? $0.displayName : "@\($0.handle)")" }.joined(separator: ", "))
        }
    }

    private var publishBar: some View {
        VStack(spacing: 6) {
            if let progress {
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text(progress) }.frame(maxWidth: .infinity, minHeight: 40)
            } else {
                Button {
                    if !backend.isSignedIn { showSignIn = true }
                    else if isPlanned { publish(at: plannedAt) }
                    else { confirmPublish = true }
                } label: {
                    Label(isPlanned ? "Zamanla: \(plannedAt.formatted(.dateTime.day().month().hour().minute().locale(.turkish)))" : "Şimdi paylaş",
                          systemImage: isPlanned ? "clock" : "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(prominent: true))
                .disabled(!canPublish)
                if isPlanned && plannedAt <= .now { Text("İleri bir saat seç.").font(.caption) }
            }
        }
        .foregroundStyle(Paper.ink)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }

    private var form: some View {
        Form {
            Group {
            SwiftUI.Section("Müşteri") {
                ClientLabel(client: client).font(.headline)
            }

            MediaPicker(media: $media, isImporting: $isImporting)

            SwiftUI.Section("Metin") {
                TextEditor(text: $caption)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 140)
                Text("\(caption.count) karakter").font(.caption).foregroundStyle(.secondary)
            }

            SwiftUI.Section("Yapay zeka ile öner") {
                TextField("Konu (ör. yeni kahve menüsü tanıtımı)", text: $brief)
                Button {
                    Task { await suggest() }
                } label: {
                    Label(isWorking ? "Hazırlanıyor…" : "3 öneri getir", systemImage: "sparkles")
                }
                .disabled(brief.isEmpty || isWorking)
                if let aiMessage { Text(aiMessage).font(.callout).foregroundStyle(.secondary) }
                ForEach(suggestions, id: \.self) { s in
                    Button { caption = s } label: { Text(s).multilineTextAlignment(.leading) }
                        .buttonStyle(.plain)
                }
            }

            SwiftUI.Section("Hesaplar") {
                if accounts.isEmpty {
                    Text("\(client.name) sayfasına henüz hesap bağlanmadı. Taslağı yine de kaydedebilirsin.")
                        .foregroundStyle(.secondary)
                }
                ForEach(accounts) { account in
                    Toggle(isOn: Binding(
                        get: { selected.contains(account.id) },
                        set: { on in if on { selected.insert(account.id) } else { selected.remove(account.id) } }
                    )) {
                        AccountLabel(account: account)
                    }
                    if selected.contains(account.id) && selected.count > 1 { override(for: account) }
                }
            }

            if hasKinds {
                SwiftUI.Section {
                    Picker("Biçim", selection: $kind) { ForEach(PublishKind.allCases) { Text($0.displayName).tag($0) } }
                        .pickerStyle(.segmented)
                } header: {
                    Text("Biçim")
                } footer: {
                    if kind == .feed && platforms.contains(.instagram) { Text("Instagram tek videoyu her zaman Reels olarak yayınlar.") }
                }
            }

            if platforms.contains(.youtube) {
                SwiftUI.Section("YouTube") {
                    TextField("Başlık", text: $title)
                    Picker("Görünürlük", selection: $privacy) { ForEach(PostPrivacy.allCases) { Text($0.displayName).tag($0) } }
                    Toggle("Çocuklara özel içerik", isOn: $madeForKids)
                }
            }

            SwiftUI.Section {
                Toggle("Yayın tarihi belirle", isOn: $isPlanned)
                if isPlanned {
                    DatePicker("Tarih", selection: $plannedAt, in: Date.now...)
                        .environment(\.locale, .turkish)
                }
            } header: {
                Text("Plan")
            } footer: {
                Text("Zamanlanan gönderi, uygulama kapalı olsa da bu saatte paylaşılır.")
            }

            SwiftUI.Section("Kontrol") {
                if platforms.isEmpty {
                    Text("Kontrol için en az bir hesap seç.").foregroundStyle(.secondary)
                } else if issues.isEmpty {
                    Label("Sorun yok", systemImage: "checkmark.circle").foregroundStyle(.green)
                } else {
                    ForEach(issues) { issue in
                        Label("\(issue.platform.displayName): \(issue.message)",
                              systemImage: issue.severity == .error ? "xmark.octagon" : "exclamationmark.triangle")
                            .foregroundStyle(issue.severity == .error ? .red : .orange)
                    }
                }
            }
            }
            .listRowBackground(Paper.card)
        }
        .paperForm()
    }

    @ViewBuilder private func override(for account: SocialAccount) -> some View {
        if overrides[account.id] != nil {
            VStack(alignment: .leading, spacing: 6) {
                TextEditor(text: Binding(get: { overrides[account.id] ?? "" }, set: { overrides[account.id] = $0 }))
                    .scrollContentBackground(.hidden).frame(minHeight: 80)
                    .accessibilityLabel("\(account.platform.displayName) metni")
                Button("Ortak metni kullan") { overrides[account.id] = nil }.buttonStyle(.borderless).font(.callout).foregroundStyle(Paper.accent)
            }
        } else {
            Button("Bu hesap için ayrı metin yaz") { overrides[account.id] = caption }.buttonStyle(.borderless).font(.callout).foregroundStyle(Paper.accent)
        }
    }

    private func load() {
        plannedAt = max(post?.scheduledAt ?? .distantPast, Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)
        guard draft == nil, let post else { return }
        draft = post
        caption = post.caption
        media = post.media
        kind = post.kind
        title = post.title
        privacy = post.privacy
        madeForKids = post.madeForKids
        if let date = post.scheduledAt { isPlanned = true; plannedAt = date }
        selected = Set((post.targets ?? []).map(\.accountID))
        overrides = Dictionary((post.targets ?? []).filter { !$0.captionOverride.isEmpty }.map { ($0.accountID, $0.captionOverride) },
                               uniquingKeysWith: { a, _ in a })
    }

    @discardableResult
    private func save() -> Post? {
        let saved = draft ?? Post(client: client)
        do {
            if draft == nil { context.insert(saved) }
            try saved.setTargets(selectedAccounts)
            for target in saved.targets ?? [] { target.captionOverride = overrides[target.accountID] ?? "" }
            saved.caption = caption
            saved.media = media
            saved.kind = effectiveKind
            saved.title = title
            saved.privacy = privacy
            saved.madeForKids = madeForKids
            saved.scheduledAt = isPlanned ? plannedAt : nil
            try context.save()
            draft = saved
            return saved
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func publish(at date: Date?) {
        guard let saved = save() else { return }
        progress = "Hazırlanıyor…"
        Task {
            defer { progress = nil }
            do {
                try await backend.publish(saved, at: date) { progress = $0 }
                dismiss()
            } catch BackendError.rejected("subscription_required") {
                showPaywall = true
            } catch {
                errorMessage = "\(error.localizedDescription) Gönderi taslak olarak kaydedildi."
            }
        }
    }

    private func suggest() async {
        isWorking = true
        defer { isWorking = false }
        aiMessage = nil
        let platform = platforms.first ?? .instagram
        do {
            suggestions = try await ai.suggestCaptions(brief: brief, platform: platform, count: 3)
        } catch {
            suggestions = []
            aiMessage = error.localizedDescription
        }
    }
}
