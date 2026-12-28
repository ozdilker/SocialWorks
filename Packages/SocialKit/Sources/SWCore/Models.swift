import Foundation
import SwiftData

/// Müşteri sayfası: hesaplar, içerikler ve plan bir müşteriye aittir, başka müşteriyle karışmaz.
@Model
public final class Client {
    public var id: UUID = UUID()
    public var name: String = ""
    public var colorRaw: String = ClientColor.blue.rawValue
    /// Sunucudaki clients.id
    public var remoteID: String = ""
    public var createdAt: Date = Date()
    /// Doluysa sayfa arşivdedir.
    public var archivedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \SocialAccount.client)
    public var accounts: [SocialAccount]? = []
    @Relationship(deleteRule: .cascade, inverse: \Post.client)
    public var posts: [Post]? = []

    public var color: ClientColor {
        get { ClientColor(rawValue: colorRaw) ?? .blue }
        set { colorRaw = newValue.rawValue }
    }

    public var isArchived: Bool { archivedAt != nil }

    public init(name: String, color: ClientColor = .blue) {
        self.name = name
        self.colorRaw = color.rawValue
    }
}

/// Bağlı bir sosyal hesap. Erişim anahtarları burada DEĞİL, sunucuda şifreli tutulur.
@Model
public final class SocialAccount {
    public var id: UUID = UUID()
    public var platformRaw: String = Platform.instagram.rawValue
    public var handle: String = ""
    public var displayName: String = ""
    /// Sunucudaki social_accounts.id
    public var remoteID: String = ""
    public var connectedAt: Date = Date()
    /// Platform izni geçersiz oldu; kullanıcı hesabı yeniden bağlamalı.
    public var needsReconnect: Bool = false
    public private(set) var client: Client?

    public var platform: Platform {
        get { Platform(rawValue: platformRaw) ?? .instagram }
        set { platformRaw = newValue.rawValue }
    }

    public init(client: Client, platform: Platform, handle: String, displayName: String = "", remoteID: String = "") {
        self.platformRaw = platform.rawValue
        self.handle = handle
        self.displayName = displayName
        self.remoteID = remoteID
        self.client = client
    }
}

public enum PostStatus: String, Codable, Sendable {
    case draft, scheduled, publishing, published, failed
}

public enum PostError: LocalizedError, Equatable {
    case accountOfAnotherClient

    public var errorDescription: String? { "Seçilen hesaplardan biri bu müşteriye ait değil." }
}

/// Gönderiye eklenmiş, yayına hazır (JPEG/MP4) dosya. Dosyalar uygulamanın medya klasöründedir.
public struct MediaItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var fileName: String
    public var kind: MediaInfo.Kind
    public var width: Int
    public var height: Int
    public var durationSeconds: Double?

    public init(id: UUID = UUID(), fileName: String, kind: MediaInfo.Kind, width: Int, height: Int, durationSeconds: Double? = nil) {
        self.id = id; self.fileName = fileName; self.kind = kind
        self.width = width; self.height = height; self.durationSeconds = durationSeconds
    }

    public var info: MediaInfo { MediaInfo(kind: kind, width: width, height: height, durationSeconds: durationSeconds) }
}

/// Tek bir gönderi: ortak metin ve medya, platform başına hedefler.
@Model
public final class Post {
    public var id: UUID = UUID()
    public var createdAt: Date = Date()
    public var caption: String = ""
    /// `media` dizisinin JSON karşılığı.
    private var mediaData: Data?
    /// Başka cihazda hazırlanan gönderide dosyalar bu cihazda yoktur; yalnızca sayısı bilinir.
    public var remoteMediaCount: Int = 0
    public var kindRaw: String = PublishKind.feed.rawValue
    /// YouTube başlığı, görünürlüğü ve çocuk içeriği beyanı.
    public var title: String = ""
    public var privacyRaw: String = PostPrivacy.public.rawValue
    public var madeForKids: Bool = false
    /// Taslak dışındaki durumlar sunucudan gelir (bkz. `PostSync`).
    public var statusRaw: String = PostStatus.draft.rawValue
    /// Planlanan yayın zamanı. Kuyruğa alınana kadar durum taslak kalır.
    public var scheduledAt: Date?
    public var publishedAt: Date?
    /// Gönderinin müşterisi oluşturulduktan sonra değişmez.
    public private(set) var client: Client?
    @Relationship(deleteRule: .cascade, inverse: \PostTarget.post)
    public var targets: [PostTarget]? = []

    public var status: PostStatus {
        get { PostStatus(rawValue: statusRaw) ?? .draft }
        set { statusRaw = newValue.rawValue }
    }

    public var media: [MediaItem] {
        get { mediaData.flatMap { try? JSONDecoder().decode([MediaItem].self, from: $0) } ?? [] }
        set { mediaData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    public var kind: PublishKind {
        get { PublishKind(rawValue: kindRaw) ?? .feed }
        set { kindRaw = newValue.rawValue }
    }

    public var privacy: PostPrivacy {
        get { PostPrivacy(rawValue: privacyRaw) ?? .public }
        set { privacyRaw = newValue.rawValue }
    }

    /// Dosyaları bu cihazda olmayan gönderi yeniden hazırlanamaz.
    public var isMissingMedia: Bool { remoteMediaCount > 0 && mediaData == nil }

    /// Hesapların bir kısmında paylaşıldı, bir kısmında paylaşılamadı.
    public var isPartlyPublished: Bool { status == .failed && (targets ?? []).contains { $0.status == .published } }

    public init(client: Client, caption: String = "") {
        self.caption = caption
        self.client = client
    }

    /// Hedef hesapları belirler. Hesaplardan biri başka müşteriye aitse hiçbir şeyi değiştirmeden hata verir.
    /// Seçili kalan hesapların hedefleri (platforma özel metin, sonuç) korunur.
    public func setTargets(_ accounts: [SocialAccount]) throws {
        guard let client, accounts.allSatisfy({ $0.client?.id == client.id }) else {
            throw PostError.accountOfAnotherClient
        }
        let wanted = Set(accounts.map(\.id))
        let current = targets ?? []
        let kept = current.filter { wanted.contains($0.accountID) }
        let keptIDs = Set(kept.map(\.accountID))
        for target in current where !wanted.contains(target.accountID) { modelContext?.delete(target) }
        targets = kept + accounts.filter { !keptIDs.contains($0.id) }.map(PostTarget.init(account:))
    }
}

/// Gönderinin bir hesaba yayını (platforma özel metin, durum, sonuç).
@Model
public final class PostTarget {
    public var id: UUID = UUID()
    public var accountID: UUID = UUID()
    public var platformRaw: String = Platform.instagram.rawValue
    /// Boşsa gönderinin ortak metni kullanılır.
    public var captionOverride: String = ""
    public var statusRaw: String = PostStatus.draft.rawValue
    public var permalink: String = ""
    /// Sunucudaki hata kodu ve platformun açıklaması (bkz. `PublishProblem`).
    public var errorCode: String = ""
    public var errorMessage: String = ""
    public var post: Post?

    public var platform: Platform { Platform(rawValue: platformRaw) ?? .instagram }

    public var status: PostStatus {
        get { PostStatus(rawValue: statusRaw) ?? .draft }
        set { statusRaw = newValue.rawValue }
    }

    /// Bu hesapta paylaşılacak metin.
    public var caption: String { captionOverride.isEmpty ? post?.caption ?? "" : captionOverride }

    /// Yalnızca `Post.setTargets` üzerinden oluşturulur; müşteri denetimi orada.
    init(account: SocialAccount) {
        self.accountID = account.id
        self.platformRaw = account.platformRaw
    }
}

public enum SocialSchema {
    public static let models: [any PersistentModel.Type] = [Client.self, SocialAccount.self, Post.self, PostTarget.self]
}
