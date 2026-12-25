import Foundation
import SWCore

public struct HostedMedia: Equatable, Sendable {
    public var url: URL
    public var objectPath: String

    public init(url: URL, objectPath: String) {
        self.url = url; self.objectPath = objectPath
    }
}

/// Instagram medyayı herkese açık bir adresten çeker; bu adresi sağlayan depolama.
public protocol MediaHosting {
    func upload(_ data: Data, name: String, contentType: String) async throws -> HostedMedia
    func delete(_ items: [HostedMedia]) async
}

/// Yerel/geliştirme için medya sunucusu ayarları (adres ve kova UserDefaults'ta, anahtar anahtar zincirinde).
public enum MediaHostSettings {
    public static let urlKey = "mediaHostURL"
    public static let bucketKey = "mediaHostBucket"
    public static let tokenAccount = "media-host-key"

    public static var isConfigured: Bool { SupabaseMediaHost.fromSettings() != nil }
}

/// Supabase Storage (herkese açık kova). Instagram görseli/videoyu bu adresten çeker; yayından sonra silinir.
/// Gerekli: proje adresi, kova adı (public), yazma yetkili anahtar.
public struct SupabaseMediaHost: MediaHosting {
    public var baseURL: URL
    public var bucket: String
    public var key: String
    public var session: URLSession

    public init(baseURL: URL, bucket: String, key: String, session: URLSession = .shared) {
        self.baseURL = baseURL; self.bucket = bucket; self.key = key; self.session = session
    }

    public static func fromSettings(_ defaults: UserDefaults = .standard) -> SupabaseMediaHost? {
        guard let u = defaults.string(forKey: MediaHostSettings.urlKey),
              let url = URL(string: u.trimmingCharacters(in: .whitespaces)),
              let bucket = defaults.string(forKey: MediaHostSettings.bucketKey), !bucket.isEmpty else { return nil }
        let key = KeychainStore.load(account: MediaHostSettings.tokenAccount)
        guard !key.isEmpty else { return nil }
        return SupabaseMediaHost(baseURL: url, bucket: bucket, key: key)
    }

    public func uploadRequest(path: String, data: Data, contentType: String) -> URLRequest {
        var req = URLRequest(url: baseURL.appendingPathComponent("storage/v1/object/\(bucket)/\(path)"))
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.setValue("true", forHTTPHeaderField: "x-upsert")
        req.httpBody = data
        return req
    }

    public func publicURL(path: String) -> URL {
        baseURL.appendingPathComponent("storage/v1/object/public/\(bucket)/\(path)")
    }

    public func upload(_ data: Data, name: String, contentType: String) async throws -> HostedMedia {
        let path = "yayin/\(UUID().uuidString.prefix(8))-\(name)"
        let (body, resp) = try await session.data(for: uploadRequest(path: path, data: data, contentType: contentType))
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw PublishError.other("Medya sunucusuna yüklenemedi (\(status)): \(String(decoding: body.prefix(200), as: UTF8.self))")
        }
        return HostedMedia(url: publicURL(path: path), objectPath: path)
    }

    public func delete(_ items: [HostedMedia]) async {
        guard !items.isEmpty else { return }
        var req = URLRequest(url: baseURL.appendingPathComponent("storage/v1/object/\(bucket)"))
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["prefixes": items.map(\.objectPath)])
        _ = try? await session.data(for: req)
    }
}
