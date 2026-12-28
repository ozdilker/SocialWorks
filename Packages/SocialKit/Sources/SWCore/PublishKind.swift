import Foundation

/// Gönderinin platformdaki biçimi. Yalnızca Instagram (hepsi) ve Facebook (gönderi, Reels) ayrım yapar.
public enum PublishKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case feed, story, reels
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .feed: "Gönderi"
        case .story: "Hikâye"
        case .reels: "Reels"
        }
    }
}

/// YouTube videosunu kimlerin göreceği.
public enum PostPrivacy: String, CaseIterable, Identifiable, Codable, Sendable {
    case `public`, unlisted, `private`
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .public: "Herkese açık"
        case .unlisted: "Liste dışı"
        case .private: "Gizli"
        }
    }
}
