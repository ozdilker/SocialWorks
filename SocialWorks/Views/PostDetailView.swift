import SwiftUI
import SwiftData
import SWConnectors
import SWCore

/// Kuyruktaki ya da sonuçlanmış gönderi: her hesaptaki durum, bağlantı ve yapılabilecekler.
struct PostDetailView: View {
    let client: Client
    let post: Post

    @Environment(BackendStore.self) private var backend
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var confirmDelete = false
    @State private var confirmRetry = false
    @State private var showPaywall = false

    private var targets: [PostTarget] { (post.targets ?? []).sorted { $0.platformRaw < $1.platformRaw } }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    summary
                    SwiftUI.Section("Hesaplar") { ForEach(targets, content: row) }
                    actions
                }
                .listRowBackground(Paper.card)
            }
            .paperForm()
            .navigationTitle(post.isPartlyPublished ? "Kısmen paylaşıldı" : post.status.title)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() }.disabled(isWorking) } }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 600)
        #endif
        .interactiveDismissDisabled(isWorking)
        .errorAlert($errorMessage)
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .confirmationDialog("Gönderi silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                run { try await backend.delete(post, context: context); dismiss() }
            }
        } message: {
            Text(post.status == .scheduled ? "Planı iptal edilir ve gönderi kalıcı olarak silinir."
                 : "Yalnızca SocialWorks'teki kaydı silinir. Platformlarda paylaşılmış gönderi silinmez.")
        }
        .confirmationDialog("Yeniden paylaşılsın mı?", isPresented: $confirmRetry, titleVisibility: .visible) {
            Button("Yeniden paylaş") { run { try await backend.retry(post) } }
        } message: {
            Text("Platform yanıt vermediği için bu gönderi paylaşılmış olabilir. Önce hesabı kontrol et; yeniden paylaşırsan iki kez görünebilir.")
        }
    }

    private var summary: some View {
        SwiftUI.Section {
            ClientLabel(client: client).font(.headline)
            if !post.media.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(post.media) { MediaThumbnail(item: $0).frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 10)) }
                    }
                }
                .scrollIndicators(.hidden)
            } else if post.isMissingMedia {
                Text("\(post.remoteMediaCount) dosya, gönderinin hazırlandığı cihazda.").font(.callout).foregroundStyle(.secondary)
            }
            if !post.title.isEmpty { Text(post.title).font(.headline) }
            if !post.caption.isEmpty { Text(post.caption).textSelection(.enabled) }
            if let date = post.scheduledAt { LabeledContent("Plan", value: format(date)) }
            if let date = post.publishedAt { LabeledContent("Paylaşıldı", value: format(date)) }
        }
    }

    private func row(_ target: PostTarget) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let account = client.accounts?.first(where: { $0.id == target.accountID }) {
                    AccountLabel(account: account)
                } else {
                    Label(target.platform.displayName, systemImage: target.platform.symbolName)
                }
                Spacer()
                if target.status == .publishing { ProgressView().controlSize(.small) }
                Label(target.status.title, systemImage: target.status.symbol).labelIconToTitleSpacing(4)
                    .font(.callout).foregroundStyle(target.status.color)
            }
            if !target.errorCode.isEmpty {
                Text(PublishProblem.message(code: target.errorCode, detail: target.errorMessage, platform: target.platform))
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let url = URL(string: target.permalink), url.scheme == "https" { Link("Gönderiyi aç", destination: url).font(.callout).foregroundStyle(Paper.accent) }
        }
    }

    private var actions: some View {
        SwiftUI.Section {
            switch post.status {
            case .scheduled:
                // İptal edilen gönderi taslak olur ve `PostSheet` düzenleme ekranına geçer.
                Button("Planı durdur ve düzenle", systemImage: "pencil") { run { try await backend.cancel(post) } }
                    .disabled(post.isMissingMedia)
            case .failed:
                Button("Yeniden dene", systemImage: "arrow.clockwise") {
                    if targets.contains(where: { $0.errorCode == "result_unknown" }) { confirmRetry = true } else { run { try await backend.retry(post) } }
                }
            default: EmptyView()
            }
            if post.status != .publishing {
                Button("Taslak olarak kopyala", systemImage: "doc.on.doc", action: duplicate).disabled(post.isMissingMedia)
                Button("Sil…", systemImage: "trash", role: .destructive) { confirmDelete = true }.foregroundStyle(ClientColor.red.color)
            } else {
                Text("Paylaşım sunucuda sürüyor; uygulamayı kapatabilirsin.").font(.callout).foregroundStyle(.secondary)
            }
        } footer: {
            if post.status == .scheduled { Text("Uygulama kapalı olsa da bu saatte paylaşılır.") }
        }
        .disabled(isWorking)
    }

    private func format(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(.turkish))
    }

    private func duplicate() {
        do {
            let copy = Post(client: client, caption: post.caption)
            copy.media = try AppData.media.duplicate(post.media)
            context.insert(copy)
            copy.kind = post.kind
            copy.title = post.title
            copy.privacy = post.privacy
            copy.madeForKids = post.madeForKids
            let wanted = Set(targets.map(\.accountID))
            try copy.setTargets((client.accounts ?? []).filter { wanted.contains($0.id) })
            for target in copy.targets ?? [] {
                target.captionOverride = targets.first { $0.accountID == target.accountID }?.captionOverride ?? ""
            }
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await work() } catch BackendError.rejected("subscription_required") { showPaywall = true } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
