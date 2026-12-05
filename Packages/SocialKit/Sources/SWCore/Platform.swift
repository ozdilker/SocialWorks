import Foundation

/// Desteklenen sosyal platformlar.
public enum Platform: String, Codable, CaseIterable, Identifiable, Sendable {
    case instagram, facebook, threads, youtube, linkedin, tiktok, x

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .instagram: "Instagram"
        case .facebook: "Facebook"
        case .threads: "Threads"
        case .youtube: "YouTube"
        case .linkedin: "LinkedIn"
        case .tiktok: "TikTok"
        case .x: "X"
        }
    }

    /// Yol haritasındaki faz (1 = MVP).
    public var phase: Int {
        switch self {
        case .instagram, .facebook, .threads, .youtube: 1
        case .linkedin, .tiktok: 2
        case .x: 3
        }
    }

    public var isAvailable: Bool { phase == 1 }

    /// SF Symbol (marka logosu kullanmıyoruz: App Store 5.2).
    public var symbolName: String {
        switch self {
        case .instagram: "camera"
        case .facebook: "person.2"
        case .threads: "at"
        case .youtube: "play.rectangle"
        case .linkedin: "briefcase"
        case .tiktok: "music.note"
        case .x: "text.bubble"
        }
    }

    public var rules: PlatformRules { PlatformRules.for(self) }
}
