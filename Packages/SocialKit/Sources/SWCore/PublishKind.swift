import Foundation

/// Gönderinin platformdaki biçimi.
public enum PublishKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case feed, story, reels
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .feed: "Gönderi / kaydırmalı"
        case .story: "Hikâye"
        case .reels: "Reels (video)"
        }
    }
}
