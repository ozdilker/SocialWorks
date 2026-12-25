import SwiftUI
import SwiftData
import SWCore
import SWAI

/// Bir müşterinin gönderisini hazırlar: metin, müşterinin hesapları, plan tarihi, kontrol, yapay zeka önerisi.
/// `post` nil ise yeni taslak oluşturur.
struct ComposerView: View {
    let client: Client
    let post: Post?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var caption = ""
    @State private var brief = ""
    @State private var selected: Set<UUID> = []
    @State private var isPlanned = false
    @State private var plannedAt = Date.now
    @State private var saveError: String?
    @State private var suggestions: [String] = []
    @State private var aiMessage: String?
    @State private var isWorking = false

    private let ai: any AIProvider = AppleIntelligenceProvider()

    private var accounts: [SocialAccount] { (client.accounts ?? []).sorted { $0.connectedAt < $1.connectedAt } }
    private var selectedAccounts: [SocialAccount] { accounts.filter { selected.contains($0.id) } }
    private var platforms: [Platform] {
        Platform.allCases.filter { p in selectedAccounts.contains { $0.platform == p } }
    }

    private var issues: [PreflightIssue] {
        platforms.flatMap {
            Preflight.check(caption: caption, media: [], for: $0)
        }
    }

    var body: some View {
        NavigationStack {
            form
                .navigationTitle(post == nil ? "Yeni gönderi" : "Gönderiyi düzenle")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Taslağı kaydet", action: save) }
                }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
        #endif
        .onAppear(perform: load)
        .alert("Kaydedilemedi", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("Tamam") {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private var form: some View {
        Form {
            Group {
            SwiftUI.Section("Müşteri") {
                ClientLabel(client: client).font(.headline)
            }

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
                }
            }

            SwiftUI.Section {
                Toggle("Yayın tarihi belirle", isOn: $isPlanned)
                if isPlanned {
                    DatePicker("Tarih", selection: $plannedAt)
                        .environment(\.locale, .turkish)
                }
            } header: {
                Text("Plan")
            } footer: {
                Text("Tarih, müşterinin planında görünür. Otomatik yayın, sunucu kurulunca açılacak.")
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

    private func load() {
        plannedAt = post?.scheduledAt ?? Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        guard let post else { return }
        caption = post.caption
        isPlanned = post.scheduledAt != nil
        selected = Set((post.targets ?? []).map(\.accountID))
    }

    private func save() {
        let draft = post ?? Post(client: client)
        do {
            if post == nil { context.insert(draft) }
            try draft.setTargets(selectedAccounts)
            draft.caption = caption
            draft.scheduledAt = isPlanned ? plannedAt : nil
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            saveError = error.localizedDescription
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
