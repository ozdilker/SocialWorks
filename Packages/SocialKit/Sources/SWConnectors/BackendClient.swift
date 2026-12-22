import Foundation
import SWCore

/// Sunucu (Supabase) ayarları. Değerler Info.plist ya da xcconfig'ten gelir; henüz proje açılmadı.
public struct BackendConfig: Sendable {
    public var projectURL: URL
    /// Supabase "publishable" (anon) anahtarı. Gizli değildir; erişimi RLS kuralları korur.
    public var publishableKey: String

    public init(projectURL: URL, publishableKey: String) {
        self.projectURL = projectURL
        self.publishableKey = publishableKey
    }

    public static func fromBundle(_ bundle: Bundle = .main) -> BackendConfig? {
        guard let u = bundle.object(forInfoDictionaryKey: "SWBackendURL") as? String, let url = URL(string: u), !u.isEmpty,
              let key = bundle.object(forInfoDictionaryKey: "SWBackendKey") as? String, !key.isEmpty else { return nil }
        return BackendConfig(projectURL: url, publishableKey: key)
    }
}

public enum BackendError: LocalizedError {
    case notConfigured
    case http(Int, String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: "Sunucu henüz ayarlanmadı."
        case .http(let code, let body): "Sunucu hatası (\(code)): \(body)"
        }
    }
}

/// Uygulamanın sunucuyla konuştuğu tek yer.
/// Yayın her zaman sunucudan yapılır ("şimdi paylaş" dahil); platform anahtarları cihaza hiç gelmez.
public struct BackendClient: Sendable {
    public var config: BackendConfig
    public var session: URLSession

    public init(config: BackendConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    /// Hesap bağlama: hesap, verilen müşteri sayfasına bağlanır. Sunucudan platformun yetkilendirme adresini alır (tek kullanımlık state ile).
    /// Adres ASWebAuthenticationSession ile açılır; sunucu işi bitince socialworks://connected?platform=... adresine döner.
    /// Kullanıcı oturum anahtarı adrese konmaz, yalnızca bu istekte başlıkta gider.
    public func startConnect(platform: Platform, clientRemoteID: String, userToken: String) async throws -> URL {
        let req = try functionRequest("oauth-start", body: ["platform": platform.rawValue, "client_id": clientRemoteID], userToken: userToken)
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let s = json["authorize_url"] as? String, let url = URL(string: s) else {
            throw BackendError.http(status, String(decoding: data.prefix(300), as: UTF8.self))
        }
        return url
    }

    func functionRequest(_ name: String, body: [String: Any], userToken: String) throws -> URLRequest {
        var req = URLRequest(url: config.projectURL.appendingPathComponent("functions/v1/\(name)"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(userToken)", forHTTPHeaderField: "Authorization")
        req.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    /// Bir müşterinin gönderisini kuyruğa alır. scheduledAt nil ise hemen yayınlanır.
    /// Sunucu, hedef hesaplardan biri bu müşteriye ait değilse isteği reddeder.
    public func enqueue(clientRemoteID: String, postID: UUID, targets: [(accountRemoteID: String, caption: String)],
                        mediaPaths: [String], scheduledAt: Date?, userToken: String) async throws {
        let req = try enqueueRequest(clientRemoteID: clientRemoteID, postID: postID, targets: targets,
                                     mediaPaths: mediaPaths, scheduledAt: scheduledAt, userToken: userToken)
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw BackendError.http(status, String(decoding: data.prefix(300), as: UTF8.self))
        }
    }

    func enqueueRequest(clientRemoteID: String, postID: UUID, targets: [(accountRemoteID: String, caption: String)],
                        mediaPaths: [String], scheduledAt: Date?, userToken: String) throws -> URLRequest {
        var body: [String: Any] = [
            "client_id": clientRemoteID,
            "local_post_id": postID.uuidString,
            "media": mediaPaths,
            "targets": targets.map { ["account_id": $0.accountRemoteID, "caption": $0.caption] },
        ]
        if let scheduledAt { body["scheduled_at"] = ISO8601DateFormatter().string(from: scheduledAt) }
        return try functionRequest("enqueue-post", body: body, userToken: userToken)
    }
}
