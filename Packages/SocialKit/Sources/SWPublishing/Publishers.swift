import Foundation
import SWCore

// Cihazdan doğrudan yayın: yerel/geliştirme yedeği. Üretimde yayın sunucu tarafında yapılır
// (erişim anahtarları cihazda tutulmaz).

/// Yayın hataları (Türkçe, kullanıcıya gösterilir).
public enum PublishError: LocalizedError, Equatable, Sendable {
    case notConfigured(String)
    case invalid(String)
    case api(code: Int, message: String)
    case timeout(String)
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let m), .invalid(let m), .timeout(let m), .other(let m): return m
        case .api(let code, let message):
            switch code {
            case 190: return "Erişim anahtarının süresi dolmuş ya da geçersiz. Hesabı yeniden bağla. (\(message))"
            case 10, 200, 299: return "Bu işlem için izin yok. Anahtarı üretirken yayın iznini işaretlediğinden emin ol. (\(message))"
            case 4, 17, 32, 613: return "Meta istek sınırına takıldı; biraz sonra tekrar dene. (\(message))"
            case 9004, 9007, 2207052, 2207003: return "Instagram görseli medya sunucusundan çekemedi. Sunucu ayarını ve herkese açık olduğunu kontrol et. (\(message))"
            case 2207026, 2207023: return "Medya biçimi Instagram'a uymuyor (oran ya da süre). (\(message))"
            default: return "Meta hatası \(code): \(message)"
            }
        }
    }
}

/// Yayınlanacak içerik (cihazda üretilmiş dosyalar).
public struct PublishJob: Sendable {
    public var kind: PublishKind
    public var images: [Data]          // JPEG
    public var video: URL?             // MP4
    public var caption: String
    public var scheduledAt: Date?

    public init(kind: PublishKind, images: [Data] = [], video: URL? = nil, caption: String, scheduledAt: Date? = nil) {
        self.kind = kind; self.images = images; self.video = video; self.caption = caption; self.scheduledAt = scheduledAt
    }
}

public struct PublishResult: Equatable, Sendable {
    public var remoteID: String
    public var permalink: String

    public init(remoteID: String, permalink: String) {
        self.remoteID = remoteID; self.permalink = permalink
    }
}

public protocol SocialPublisher {
    func publish(_ job: PublishJob) async throws -> PublishResult
}

/// Meta Graph API için ortak HTTP yardımcıları.
public enum GraphHTTP {
    public static let version = "v23.0"

    public static func decode(_ data: Data, response: URLResponse) throws -> [String: Any] {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let err = json["error"] as? [String: Any] {
            let code = (err["error_subcode"] as? Int) ?? (err["code"] as? Int) ?? status
            let top = (err["code"] as? Int) ?? status
            let msg = (err["error_user_msg"] as? String) ?? (err["message"] as? String) ?? "Bilinmeyen hata"
            // 190 gibi üst kodlar öncelikli; alt kod yalnızca tanınıyorsa kullanılır.
            let known: Set<Int> = [9004, 9007, 2207052, 2207003, 2207026, 2207023]
            throw PublishError.api(code: known.contains(code) ? code : top, message: msg)
        }
        guard (200..<300).contains(status) else {
            throw PublishError.other("Sunucu hatası (\(status)): \(String(decoding: data.prefix(200), as: UTF8.self))")
        }
        return json
    }

    public static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = Data((c.percentEncodedQuery ?? "").utf8)
        return req
    }

    public static func get(_ url: URL, _ query: [String: String]) -> URLRequest {
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 60
        return req
    }

    public static func multipart(_ url: URL, fields: [String: String], files: [(name: String, filename: String, mime: String, data: Data)],
                                 boundary: String = "SW-\(UUID().uuidString)") -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        func add(_ s: String) { body.append(Data(s.utf8)) }
        for (k, v) in fields.sorted(by: { $0.key < $1.key }) {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n")
        }
        for f in files {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(f.name)\"; filename=\"\(f.filename)\"\r\nContent-Type: \(f.mime)\r\n\r\n")
            body.append(f.data); add("\r\n")
        }
        add("--\(boundary)--\r\n")
        req.httpBody = body
        return req
    }
}

// MARK: Ön kontrol

/// Biçime (akış/hikâye/Reels) ve medya sunucusuna bağlı, API'ye gitmeden yakalanabilen sorunlar.
/// Metin uzunluğu, etiket sayısı, görsel sayısı ve oranı `SWCore.Preflight` ile denetlenir; burada tekrarlanmaz.
public enum PublishPreflight {
    public static func problems(platform: Platform, kind: PublishKind, media: [MediaInfo], hostReady: Bool,
                                videoBytes: Int = 0) -> [String] {
        var out: [String] = []
        let imageCount = media.filter { $0.kind == .image }.count
        let video = media.first { $0.kind == .video }
        if platform == .instagram {
            if videoBytes > 50_000_000 && (kind == .reels || kind == .story) {
                out.append("Video \(videoBytes / 1_000_000) MB; ücretsiz medya sunucusu planı 50 MB üstünü kabul etmez.")
            }
            if let s = video?.durationSeconds {
                if kind == .reels && (s < 3 || s > 900) { out.append("Reels 3 saniye ile 15 dakika arasında olmalı (video \(Int(s)) sn).") }
                if kind == .story && imageCount == 0 && s > 60 { out.append("Hikâye videosu en çok 60 saniye olabilir.") }
            }
            if !hostReady {
                out.append(kind == .reels ? "Reels videosu için medya sunucusu ayarlı olmalı."
                    : "Medya sunucusu ayarlı değil. Instagram görseli herkese açık bir adresten çeker.")
            }
        }
        switch kind {
        case .feed:
            if imageCount == 0 { out.append("Yayınlanacak görsel yok.") }
        case .story:
            if imageCount == 0 && video == nil { out.append("Hikâye için görsel ya da video hazır değil.") }
            if imageCount > 1 { out.append("Hikâyeye tek görsel gider; diğerlerini kaldır ya da kaydırmalı gönderi seç.") }
            if platform == .facebook { out.append("Facebook Sayfa hikâyesi bu sürümde desteklenmiyor.") }
        case .reels:
            if video == nil { out.append("Önce Reels videosunu hazırla.") }
        }
        return out
    }
}
