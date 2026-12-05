import Foundation
import SWCore

public enum AIError: LocalizedError {
    case unavailable(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable(let m), .failed(let m): m
        }
    }
}

/// Tüm yapay zeka sağlayıcılarının ortak arayüzü.
/// Varsayılan: Apple Intelligence (cihazda, ücretsiz). Gemini/OpenAI ileride kullanıcının kendi anahtarıyla eklenir.
public protocol AIProvider: Sendable {
    var name: String { get }
    /// Sağlayıcı şu an kullanılabilir mi; değilse nedeni.
    func availability() async -> Result<Void, AIError>
    /// Kısa bir konudan birkaç gönderi metni önerir.
    func suggestCaptions(brief: String, platform: Platform, count: Int) async throws -> [String]
    /// Mevcut metni bir platformun uzunluk ve tonuna uyarlar.
    func adapt(caption: String, to platform: Platform) async throws -> String
}

/// İstem (prompt) metinleri tek yerde: sağlayıcılar arasında aynı davranış için.
public enum AIPrompts {
    public static let instructions = """
    You write social media posts for content creators. Reply in the same language as the user's text. \
    Be concise and natural, avoid clichés, never invent facts, prices or dates.
    """

    public static func suggest(brief: String, platform: Platform, count: Int) -> String {
        let r = platform.rules
        let tags = r.maxHashtags.map { "at most \($0) hashtags" } ?? "a few relevant hashtags"
        return "Write \(count) different \(platform.displayName) captions about: \(brief)\n" +
            "Each must be under \(r.maxCaptionLength) characters and use \(tags)."
    }

    public static func adapt(caption: String, platform: Platform) -> String {
        let r = platform.rules
        return "Rewrite this post for \(platform.displayName). Keep the meaning, stay under \(r.maxCaptionLength) characters, " +
            "match the platform's usual tone. Return only the post.\n\n\(caption)"
    }
}
