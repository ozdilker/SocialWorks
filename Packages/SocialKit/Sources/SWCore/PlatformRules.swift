import Foundation

/// Bir platformun içerik kuralları.
/// NOT: Değerler Haziran 2026 bilgisine dayanır; yayın öncesi her platformun güncel belgesinden doğrulanmalı.
public struct PlatformRules: Sendable, Equatable {
    public var maxCaptionLength: Int
    public var maxHashtags: Int?
    public var maxImages: Int
    public var allowsVideo: Bool
    public var requiresMedia: Bool
    /// Akış görselleri için izin verilen en/boy oranı (genişlik / yükseklik).
    public var imageAspectRange: ClosedRange<Double>?
    public var maxVideoSeconds: Double?
    /// Platform kendisi ileri tarihli yayını destekliyor mu (desteklemiyorsa sunucu zamanlar).
    public var nativeScheduling: Bool

    public static func `for`(_ platform: Platform) -> PlatformRules {
        switch platform {
        case .instagram:
            PlatformRules(maxCaptionLength: 2_200, maxHashtags: 30, maxImages: 10, allowsVideo: true, requiresMedia: true,
                          imageAspectRange: 0.8...1.91, maxVideoSeconds: 900, nativeScheduling: false)
        case .facebook:
            PlatformRules(maxCaptionLength: 63_206, maxHashtags: nil, maxImages: 10, allowsVideo: true, requiresMedia: false,
                          imageAspectRange: nil, maxVideoSeconds: nil, nativeScheduling: true)
        case .threads:
            PlatformRules(maxCaptionLength: 500, maxHashtags: 1, maxImages: 20, allowsVideo: true, requiresMedia: false,
                          imageAspectRange: nil, maxVideoSeconds: 300, nativeScheduling: false)
        case .youtube:
            PlatformRules(maxCaptionLength: 5_000, maxHashtags: 15, maxImages: 0, allowsVideo: true, requiresMedia: true,
                          imageAspectRange: nil, maxVideoSeconds: nil, nativeScheduling: true)
        case .linkedin:
            PlatformRules(maxCaptionLength: 3_000, maxHashtags: nil, maxImages: 20, allowsVideo: true, requiresMedia: false,
                          imageAspectRange: nil, maxVideoSeconds: 900, nativeScheduling: false)
        case .tiktok:
            PlatformRules(maxCaptionLength: 2_200, maxHashtags: nil, maxImages: 35, allowsVideo: true, requiresMedia: true,
                          imageAspectRange: nil, maxVideoSeconds: 600, nativeScheduling: false)
        case .x:
            PlatformRules(maxCaptionLength: 280, maxHashtags: nil, maxImages: 4, allowsVideo: true, requiresMedia: false,
                          imageAspectRange: nil, maxVideoSeconds: 140, nativeScheduling: false)
        }
    }
}
