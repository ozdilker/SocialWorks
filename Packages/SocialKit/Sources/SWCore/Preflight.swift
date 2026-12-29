import Foundation

/// Gönderiye eklenen bir medya öğesinin özeti (dosyanın kendisi değil).
public struct MediaInfo: Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, Equatable { case image, video }
    public var kind: Kind
    public var width: Int
    public var height: Int
    public var durationSeconds: Double?

    public init(kind: Kind, width: Int, height: Int, durationSeconds: Double? = nil) {
        self.kind = kind; self.width = width; self.height = height; self.durationSeconds = durationSeconds
    }

    public var aspectRatio: Double { height == 0 ? 0 : Double(width) / Double(height) }
}

/// Yayın öncesi bulunan sorun.
public struct PreflightIssue: Sendable, Equatable, Identifiable {
    public enum Severity: Sendable, Equatable { case error, warning }
    public var platform: Platform
    public var severity: Severity
    public var message: String
    public var id: String { "\(platform.rawValue)|\(message)" }

    public init(platform: Platform, severity: Severity, message: String) {
        self.platform = platform; self.severity = severity; self.message = message
    }
}

/// Bir gönderiyi platform kurallarına göre yayından önce denetler.
public enum Preflight {
    public static func check(caption: String, media: [MediaInfo], for platform: Platform, kind: PublishKind = .feed,
                             title: String = "") -> [PreflightIssue] {
        let rules = platform.rules
        var issues: [PreflightIssue] = []
        func add(_ s: PreflightIssue.Severity, _ m: String) { issues.append(.init(platform: platform, severity: s, message: m)) }
        let images = media.filter { $0.kind == .image }
        let videos = media.filter { $0.kind == .video }

        // Hikâye: tek öğe, metin gitmez.
        if kind == .story {
            guard let seconds = rules.storyVideoSeconds else {
                add(.error, "Hikâye paylaşımı desteklenmiyor. Bu hesabı çıkar ya da biçimi değiştir.")
                return issues
            }
            if media.count != 1 { add(.error, "Hikâye için tek bir görsel ya da video ekle.") }
            if !caption.isEmpty { add(.warning, "Hikâyede metin paylaşılmaz.") }
            checkDuration(videos, seconds, add)
            return issues
        }

        let length = length(of: caption, on: platform)
        if length > rules.maxCaptionLength { add(.error, "Metin \(length) karakter; sınır \(rules.maxCaptionLength).") }
        let tags = hashtagCount(in: caption)
        if let limit = rules.maxHashtags, tags > limit { add(.error, "\(tags) etiket var; sınır \(limit).") }
        if platform == .threads && tags > 1 { add(.warning, "Threads yalnızca ilk etiketi konu olarak kullanır.") }
        let mentions = count(prefix: "@", in: caption)
        if let limit = rules.maxMentions, mentions > limit { add(.error, "\(mentions) bahsetme var; sınır \(limit).") }
        let links = caption.split(whereSeparator: \.isWhitespace).filter { $0.contains("http://") || $0.contains("https://") }.count
        if let limit = rules.maxLinks, links > limit { add(.error, "\(links) bağlantı var; sınır \(limit).") }

        if let limit = rules.maxTitleLength {
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { add(.error, "Başlık gerekli.") }
            if title.count > limit { add(.error, "Başlık \(title.count) karakter; sınır \(limit).") }
            if (title + caption).contains(where: { "<>".contains($0) }) { add(.error, "Başlık ve metinde < ve > kullanılamaz.") }
        }

        if media.isEmpty {
            if rules.requiresMedia {
                add(.error, rules.maxImages == 0 ? "Bir video gerekli." : "En az bir görsel ya da video gerekli.")
            } else if caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                add(.error, "Metin ya da medya ekle.")
            }
        }
        if images.count > rules.maxImages {
            add(.error, rules.maxImages == 0 ? "Bu platform görsel kabul etmiyor." : "En çok \(rules.maxImages) görsel eklenebilir.")
        }
        if videos.count > rules.maxVideos { add(.error, "En çok \(rules.maxVideos) video eklenebilir.") }
        if !images.isEmpty && !videos.isEmpty && rules.maxImages > 0 {
            if !rules.allowsMixedMedia { add(.error, "Görsel ve video aynı gönderide paylaşılamaz.") }
            else if media.count > rules.maxMedia { add(.error, "En çok \(rules.maxMedia) görsel ve video eklenebilir.") }
        }

        if kind == .reels, let seconds = rules.reelsSeconds {
            if media.count != 1 || videos.count != 1 { add(.error, "Reels için tek bir video ekle.") }
            if let video = videos.first, video.aspectRatio > 0.6 { add(.warning, "Reels için dikey (9:16) video önerilir.") }
            checkDuration(videos, seconds, add)
        } else if let seconds = rules.videoSeconds {
            checkDuration(videos, seconds, add)
        }
        // Kaydırmalı gönderide tüm öğeler ilkinin oranına uyar.
        if let range = rules.imageAspectRange, images.contains(where: { !range.contains($0.aspectRatio) }) {
            add(.warning, "Görsel oranı uymuyor; sığdırmak için kenar eklenecek.")
        }
        return issues
    }

    private static func checkDuration(_ videos: [MediaInfo], _ range: ClosedRange<Double>, _ add: (PreflightIssue.Severity, String) -> Void) {
        let durations = videos.compactMap(\.durationSeconds)
        // Dönüştürme süreyi birkaç kare oynatabilir.
        if durations.contains(where: { $0 > range.upperBound + 0.1 }) { add(.error, "Video en çok \(Int(range.upperBound)) saniye olabilir.") }
        if durations.contains(where: { $0 < range.lowerBound - 0.1 }) { add(.error, "Video en az \(Int(range.lowerBound)) saniye olmalı.") }
    }

    /// Platformun saydığı uzunluk: Threads emojileri, YouTube metnin tamamını UTF-8 bayt sayısıyla sayar.
    public static func length(of text: String, on platform: Platform) -> Int {
        switch platform {
        case .threads:
            text.reduce(0) { total, c in
                let isEmoji = c.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
                return total + (isEmoji ? c.utf8.count : 1)
            }
        case .youtube: text.utf8.count
        default: text.count
        }
    }

    public static func hashtagCount(in text: String) -> Int { count(prefix: "#", in: text) }

    private static func count(prefix: String, in text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).filter { $0.hasPrefix(prefix) && $0.count > 1 }.count
    }
}
