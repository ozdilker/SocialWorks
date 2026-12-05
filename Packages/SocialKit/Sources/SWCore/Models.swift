import Foundation
import SwiftData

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

    public var platform: Platform {
        get { Platform(rawValue: platformRaw) ?? .instagram }
        set { platformRaw = newValue.rawValue }
    }

    public init(platform: Platform, handle: String, displayName: String = "", remoteID: String = "") {
        self.platformRaw = platform.rawValue
        self.handle = handle
        self.displayName = displayName
        self.remoteID = remoteID
    }
}

public enum PostStatus: String, Codable, Sendable {
    case draft, scheduled, publishing, published, failed
}

/// Tek bir gönderi: ortak metin ve medya, platform başına hedefler.
@Model
public final class Post {
    public var id: UUID = UUID()
    public var createdAt: Date = Date()
    public var caption: String = ""
    /// Uygulama belgeler klasöründeki medya dosya adları.
    public var mediaFileNames: [String] = []
    public var statusRaw: String = PostStatus.draft.rawValue
    public var scheduledAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \PostTarget.post)
    public var targets: [PostTarget]? = []

    public var status: PostStatus {
        get { PostStatus(rawValue: statusRaw) ?? .draft }
        set { statusRaw = newValue.rawValue }
    }

    public init(caption: String = "") { self.caption = caption }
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
    public var errorMessage: String = ""
    public var post: Post?

    public var platform: Platform { Platform(rawValue: platformRaw) ?? .instagram }

    public init(account: SocialAccount) {
        self.accountID = account.id
        self.platformRaw = account.platformRaw
    }
}

public enum SocialSchema {
    public static let models: [any PersistentModel.Type] = [SocialAccount.self, Post.self, PostTarget.self]
}
