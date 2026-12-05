import Foundation

/// Gönderiye eklenen bir medya öğesinin özeti (dosyanın kendisi değil).
public struct MediaInfo: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case image, video }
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
}

/// Bir gönderiyi platform kurallarına göre yayından önce denetler.
public enum Preflight {
    public static func check(caption: String, media: [MediaInfo], for platform: Platform) -> [PreflightIssue] {
        let rules = platform.rules
        var issues: [PreflightIssue] = []
        func add(_ s: PreflightIssue.Severity, _ m: String) { issues.append(.init(platform: platform, severity: s, message: m)) }

        if caption.count > rules.maxCaptionLength {
            add(.error, "Metin \(caption.count) karakter; sınır \(rules.maxCaptionLength).")
        }
        if let maxTags = rules.maxHashtags {
            let tags = hashtagCount(in: caption)
            if tags > maxTags { add(.error, "\(tags) etiket var; sınır \(maxTags).") }
        }
        if rules.requiresMedia && media.isEmpty {
            add(.error, "En az bir görsel ya da video gerekli.")
        }
        let images = media.filter { $0.kind == .image }
        let videos = media.filter { $0.kind == .video }
        if images.count > rules.maxImages {
            add(.error, rules.maxImages == 0 ? "Bu platform görsel kabul etmiyor." : "En çok \(rules.maxImages) görsel eklenebilir.")
        }
        if !videos.isEmpty && !rules.allowsVideo { add(.error, "Bu platform video kabul etmiyor.") }
        if let range = rules.imageAspectRange {
            for image in images where !range.contains(image.aspectRatio) {
                add(.warning, "Görsel oranı uymuyor; sığdırmak için kenar eklenecek.")
                break
            }
        }
        if let maxSec = rules.maxVideoSeconds {
            for video in videos where (video.durationSeconds ?? 0) > maxSec {
                add(.error, "Video en çok \(Int(maxSec)) saniye olabilir.")
                break
            }
        }
        return issues
    }

    public static func hashtagCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).filter { $0.hasPrefix("#") && $0.count > 1 }.count
    }
}
