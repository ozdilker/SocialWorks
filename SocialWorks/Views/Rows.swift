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

extension PostStatus {
    var title: String {
        switch self {
        case .draft: "Taslak"
        case .scheduled: "Planlandı"
        case .publishing: "Paylaşılıyor"
        case .published: "Paylaşıldı"
        case .failed: "Paylaşılamadı"
        }
    }

    var symbol: String {
        switch self {
        case .draft: "pencil"
        case .scheduled: "clock"
        case .publishing: "arrow.up.circle"
        case .published: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    @MainActor var color: Color {
        switch self {
        case .published: ClientColor.green.color
        case .failed: ClientColor.red.color
        default: Paper.inkSoft
        }
    }
}

/// Gönderi satırı. `showsClient`: birden çok müşterinin birlikte listelendiği ekranlarda.
struct PostRow: View {
    let post: Post
    var showsClient = false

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
                    Label(post.isPartlyPublished ? "Kısmen paylaşıldı" : post.status.title, systemImage: post.status.symbol)
                        .labelIconToTitleSpacing(4).foregroundStyle(post.status.color)
                    if let date = post.scheduledAt ?? post.publishedAt {
                        Text(date.formatted(.dateTime.day().month().hour().minute().locale(.turkish)))
                    }
                    ForEach((post.targets ?? []).sorted { $0.platformRaw < $1.platformRaw }) { target in
                        Image(systemName: target.platform.symbolName).accessibilityLabel(target.platform.displayName)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .font(.caption)
                .foregroundStyle(Paper.inkSoft)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Paper.heading).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var thumbnail: some View {
        if let item = post.media.first {
            MediaThumbnail(item: item).frame(width: 58, height: 42).clipShape(.rect(cornerRadius: 7)).accessibilityHidden(true)
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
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

/// Gönderiye eklenmiş dosyanın küçük görüntüsü.
struct MediaThumbnail: View {
    let item: MediaItem
    @State private var image: CGImage?

    var body: some View {
        Paper.track
            .overlay {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
            }
            .overlay {
                if item.kind == .video {
                    Image(systemName: "play.fill").font(.caption).foregroundStyle(.white).padding(6)
                        .background(.black.opacity(0.45), in: .circle)
                }
            }
            .clipped()
            .task(id: item.id) { image = await AppData.media.thumbnail(for: item) }
    }
}

/// Taslağı düzenleme, diğer gönderileri sonuç ekranında açar. Gönderi kuyruğa girince ya da çıkınca ekran kendiliğinden değişir.
struct PostSheet: View {
    let post: Post

    var body: some View {
        if let client = post.client {
            if post.status == .draft { ComposerView(client: client, post: post) } else { PostDetailView(client: client, post: post) }
        }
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
