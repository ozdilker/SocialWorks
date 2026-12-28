import Foundation

/// Bir platformun içerik kuralları.
/// Instagram, Facebook, Threads ve YouTube değerleri 28 Aralık 2026'da platformların belgelerinden alındı.
/// Diğerleri henüz açık değil; açılmadan önce doğrulanmalı.
public struct PlatformRules: Sendable, Equatable {
    public var maxCaptionLength: Int
    public var maxHashtags: Int? = nil
    public var maxMentions: Int? = nil
    public var maxLinks: Int? = nil
    /// Bir gönderideki en çok görsel ve toplam öğe sayısı.
    public var maxImages: Int
    public var maxVideos: Int = 1
    public var maxMedia: Int
    /// Görsel ve video aynı gönderide olabilir mi (kaydırmalı).
    public var allowsMixedMedia = false
    public var requiresMedia = false
    /// Akış görselleri için izin verilen en/boy oranı (genişlik / yükseklik).
    public var imageAspectRange: ClosedRange<Double>? = nil
    public var videoSeconds: ClosedRange<Double>? = nil
    /// Reels olarak paylaşılan videonun süresi; platform Reels ayrımı yapmıyorsa nil.
    public var reelsSeconds: ClosedRange<Double>? = nil
    public var storyVideoSeconds: ClosedRange<Double>? = nil
    public var maxTitleLength: Int? = nil

    public static func `for`(_ platform: Platform) -> PlatformRules {
        switch platform {
        case .instagram:
            PlatformRules(maxCaptionLength: 2_200, maxHashtags: 30, maxMentions: 20, maxImages: 20, maxVideos: 20, maxMedia: 20,
                          allowsMixedMedia: true, requiresMedia: true, imageAspectRange: 0.8...1.91, videoSeconds: 3...900,
                          reelsSeconds: 3...900, storyVideoSeconds: 3...60)
        case .facebook:
            PlatformRules(maxCaptionLength: 63_206, maxImages: 10, maxMedia: 10, videoSeconds: 1...14_400, reelsSeconds: 3...90)
        case .threads:
            PlatformRules(maxCaptionLength: 500, maxLinks: 5, maxImages: 20, maxVideos: 20, maxMedia: 20, allowsMixedMedia: true,
                          videoSeconds: 0...300)
        case .youtube:
            PlatformRules(maxCaptionLength: 5_000, maxImages: 0, maxMedia: 1, requiresMedia: true, maxTitleLength: 100)
        case .linkedin:
            PlatformRules(maxCaptionLength: 3_000, maxImages: 20, maxMedia: 20, videoSeconds: 3...900)
        case .tiktok:
            PlatformRules(maxCaptionLength: 2_200, maxImages: 35, maxMedia: 35, requiresMedia: true, videoSeconds: 3...600)
        case .x:
            PlatformRules(maxCaptionLength: 280, maxImages: 4, maxMedia: 4, videoSeconds: 0...140)
        }
    }
}
