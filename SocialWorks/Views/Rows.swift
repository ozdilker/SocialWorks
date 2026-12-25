import SwiftUI
import SWCore

/// Müşteri adı ve rengi. Yanlış müşteriden paylaşımı önlemek için müşterinin geçtiği her ekranda aynı görünür.
struct ClientLabel: View {
    let client: Client

    var body: some View {
        Label {
            Text(client.name)
        } icon: {
            Image(systemName: "circle.fill").foregroundStyle(client.color.color)
        }
    }
}

struct AccountLabel: View {
    let account: SocialAccount

    /// Facebook Sayfalarının kullanıcı adı olmayabilir; o zaman Sayfa adı gösterilir.
    private var name: String { account.handle.isEmpty ? account.displayName : "@\(account.handle)" }

    var body: some View {
        Label("\(account.platform.displayName) · \(name)", systemImage: account.platform.symbolName)
    }
}

/// Gönderi satırı. `showsClient`: birden çok müşterinin birlikte listelendiği ekranlarda.
struct PostRow: View {
    let post: Post
    var showsClient = false

    private var status: String {
        switch post.status {
        case .draft: "Taslak"
        case .scheduled: "Planlandı"
        case .publishing: "Yayınlanıyor"
        case .published: "Yayınlandı"
        case .failed: "Yayınlanamadı"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 3) {
                if showsClient, let client = post.client {
                    HStack(spacing: 5) {
                        Circle().fill(client.color.color).frame(width: 8, height: 8)
                        Text(client.name).font(.caption.weight(.semibold)).foregroundStyle(Paper.ink)
                    }
                }
                Text(post.caption.isEmpty ? "Metinsiz gönderi" : post.caption).lineLimit(2).foregroundStyle(Paper.ink)
                HStack(spacing: 8) {
                    Text(status)
                    if let date = post.scheduledAt {
                        Text(date.formatted(.dateTime.day().month().hour().minute().locale(.turkish)))
                    }
                    ForEach((post.targets ?? []).sorted { $0.platformRaw < $1.platformRaw }) { target in
                        Image(systemName: target.platform.symbolName).accessibilityLabel(target.platform.displayName)
                    }
                }
                .font(.caption)
                .foregroundStyle(Paper.inkSoft)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Paper.heading).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    private var thumbnail: some View {
        let tint = post.client?.color.color ?? Paper.accent
        return ZStack {
            LinearGradient(colors: Paper.thumbnailSky, startPoint: .top, endPoint: .bottom)
            ForEach(0..<3) { i in
                Hills(level: 0.5 + Double(i) * 0.17, height: 0.12, waves: 1.1, phase: Double(i) * 2)
                    .fill(tint.opacity(0.4 + Double(i) * 0.28))
            }
        }
        .frame(width: 58, height: 42)
        .clipShape(.rect(cornerRadius: 7))
        .accessibilityHidden(true)
    }
}

/// Kart içinde ayraçlı satırlar.
struct PostList: View {
    let posts: [Post]
    var showsClient = false
    let open: (Post) -> Void
    var delete: ((Post) -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            ForEach(posts) { post in
                if post.id != posts.first?.id { Divider() }
                Button { open(post) } label: { PostRow(post: post, showsClient: showsClient) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if let delete { Button("Sil", systemImage: "trash", role: .destructive) { delete(post) } }
                    }
            }
        }
    }
}
