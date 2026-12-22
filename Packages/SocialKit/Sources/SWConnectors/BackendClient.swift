import Foundation
import SWCore

/// Sunucu (Supabase) ayarları. Değerler Info.plist'ten gelir (project.yml).
public struct BackendConfig: Sendable {
    public var projectURL: URL
    /// Supabase "publishable" anahtarı. Gizli değildir; erişimi RLS kuralları korur.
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

public enum BackendError: LocalizedError, Equatable {
    case notConfigured
    case notSignedIn
    /// Sunucunun ya da bağlama akışının döndürdüğü neden kodu.
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: "Sunucu henüz ayarlanmadı."
        case .notSignedIn: "Bu işlem için giriş yapmalısın."
        case .rejected(let code):
            switch code {
            case "subscription_required": "Müşteri sayfasını sunucuda açmak için etkin bir abonelik gerekiyor."
            case "client_limit_reached": "Paketindeki müşteri sayısı doldu. Bir sayfayı arşivle ya da paketini yükselt."
            case "client_not_found": "Bu müşteri sayfası sunucuda bulunamadı. Yeniden dene."
            case "account_in_other_client": "Bu hesap başka bir müşterinin sayfasına bağlı. Önce oradan kaldır."
            case "platform_not_configured": "Bu platformun geliştirici bilgileri sunucuya henüz girilmedi."
            case "missing_permission": "Yayın için gereken izinlerin hepsi verilmedi. Yeniden bağlarken izinleri açık bırak."
            case "no_page": "Yayın yetkin olan bir Facebook Sayfası bulunamadı."
            case "no_channel": "Bu Google hesabında YouTube kanalı bulunamadı."
            case "state_expired", "choice_expired": "Bağlantının süresi doldu. Yeniden dene."
            case "denied": "Bağlantıya izin verilmedi."
            case "provider_disabled", "validation_failed": "Apple ile giriş sunucuda henüz açılmadı."
            default: "Sunucu isteği tamamlayamadı (\(code))."
            }
        }
    }
}

/// Oturum. Uygulama bunu anahtar zincirinde saklar.
public struct AuthSession: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date

    public var needsRefresh: Bool { expiresAt.timeIntervalSinceNow < 60 }
}

public struct PageOption: Decodable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
}

/// Hesap bağlama akışının sonucu (`socialworks://connected?...`).
public enum ConnectResult: Equatable, Sendable {
    case connected
    /// Birden çok Facebook Sayfası var; hangisinin bağlanacağı seçilmeli.
    case choosePage(choiceID: String)

    public init(callback: URL) throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        switch value("status") {
        case "ok": self = .connected
        case "choose":
            guard let id = value("choice") else { throw BackendError.rejected("state_expired") }
            self = .choosePage(choiceID: id)
        default: throw BackendError.rejected(value("reason") ?? "server_error")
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

    // MARK: Oturum

    public func signIn(appleIDToken: String, nonce: String) async throws -> AuthSession {
        try await token(grant: "id_token", body: ["provider": "apple", "id_token": appleIDToken, "nonce": nonce])
    }

    public func refresh(_ session: AuthSession) async throws -> AuthSession {
        try await token(grant: "refresh_token", body: ["refresh_token": session.refreshToken])
    }

    public func signOut(userToken: String) async throws {
        _ = try await send(request("auth/v1/logout", method: "POST", query: ["scope": "local"], userToken: userToken))
    }

    private func token(grant: String, body: [String: Any]) async throws -> AuthSession {
        struct Response: Decodable { var accessToken: String; var refreshToken: String; var expiresIn: Double }
        let data = try await send(request("auth/v1/token", method: "POST", query: ["grant_type": grant], body: body))
        let r = try Self.decoder.decode(Response.self, from: data)
        return AuthSession(accessToken: r.accessToken, refreshToken: r.refreshToken, expiresAt: .now + r.expiresIn)
    }

    // MARK: Müşteri sayfaları

    public func createClient(name: String, color: String, userToken: String) async throws -> RemoteClient {
        let data = try await send(request("rest/v1/rpc/create_client", method: "POST",
                                          body: ["client_name": name, "client_color": color], userToken: userToken))
        return try Self.decoder.decode(RemoteClient.self, from: data)
    }

    public func updateClient(id: String, name: String, color: String, userToken: String) async throws {
        _ = try await send(request("rest/v1/clients", method: "PATCH", query: ["id": "eq.\(id)"],
                                   body: ["name": name, "color": color], userToken: userToken))
    }

    public func setArchived(id: String, _ archived: Bool, userToken: String) async throws {
        _ = try await send(request("rest/v1/rpc/set_client_archived", method: "POST",
                                   body: ["target": id, "archived": archived], userToken: userToken))
    }

    /// Sayfayla birlikte bağlı hesaplar ve sunucudaki anahtarları da silinir.
    public func deleteClient(id: String, userToken: String) async throws {
        _ = try await send(request("rest/v1/clients", method: "DELETE", query: ["id": "eq.\(id)"], userToken: userToken))
    }

    public func clients(userToken: String) async throws -> [RemoteClient] {
        try Self.decoder.decode([RemoteClient].self, from: await send(
            request("rest/v1/clients", query: ["select": "id,name,color,archived_at", "order": "created_at"], userToken: userToken)))
    }

    // MARK: Hesaplar

    public func accounts(userToken: String) async throws -> [RemoteAccount] {
        try Self.decoder.decode([RemoteAccount].self, from: await send(
            request("rest/v1/social_accounts", query: ["select": "id,client_id,platform,handle,display_name", "order": "created_at"],
                    userToken: userToken)))
    }

    public func deleteAccount(id: String, userToken: String) async throws {
        _ = try await send(request("rest/v1/social_accounts", method: "DELETE", query: ["id": "eq.\(id)"], userToken: userToken))
    }

    /// Hesap bağlama: hesap, verilen müşteri sayfasına bağlanır. Dönen adres ASWebAuthenticationSession ile açılır;
    /// sunucu işi bitince `socialworks://connected?...` adresine döner (bkz. `ConnectResult`).
    /// Kullanıcı oturum anahtarı adrese konmaz, yalnızca bu istekte başlıkta gider.
    public func startConnect(platform: Platform, clientRemoteID: String, userToken: String) async throws -> URL {
        struct Response: Decodable { var authorizeUrl: URL }
        let data = try await send(request("functions/v1/oauth/start", method: "POST",
                                          body: ["platform": platform.rawValue, "client_id": clientRemoteID], userToken: userToken))
        return try Self.decoder.decode(Response.self, from: data).authorizeUrl
    }

    public func pageOptions(choiceID: String, userToken: String) async throws -> [PageOption] {
        struct Row: Decodable { var options: [PageOption] }
        let data = try await send(request("rest/v1/oauth_choices", query: ["select": "options", "id": "eq.\(choiceID)"], userToken: userToken))
        guard let row = try Self.decoder.decode([Row].self, from: data).first else { throw BackendError.rejected("choice_expired") }
        return row.options
    }

    public func choosePage(choiceID: String, pageID: String, userToken: String) async throws {
        _ = try await send(request("functions/v1/oauth/choose", method: "POST",
                                   body: ["choice_id": choiceID, "page_id": pageID], userToken: userToken))
    }

    // MARK: Yayın

    /// Bir müşterinin gönderisini kuyruğa alır. scheduledAt nil ise hemen yayınlanır.
    /// Sunucu, hedef hesaplardan biri bu müşteriye ait değilse isteği reddeder.
    public func enqueue(clientRemoteID: String, postID: UUID, targets: [(accountRemoteID: String, caption: String)],
                        mediaPaths: [String], scheduledAt: Date?, userToken: String) async throws {
        _ = try await send(enqueueRequest(clientRemoteID: clientRemoteID, postID: postID, targets: targets,
                                          mediaPaths: mediaPaths, scheduledAt: scheduledAt, userToken: userToken))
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
        return try request("functions/v1/enqueue-post", method: "POST", body: body, userToken: userToken)
    }

    // MARK: HTTP

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    func request(_ path: String, method: String = "GET", query: [String: String] = [:], body: [String: Any]? = nil,
                 userToken: String? = nil) throws -> URLRequest {
        var url = config.projectURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        if let userToken { req.setValue("Bearer \(userToken)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Self.error(status: status, body: data) }
        return data
    }

    /// Neden kodu yanıtın türüne göre farklı alanda gelir: kendi fonksiyonlarımız `error`,
    /// veritabanı fonksiyonlarındaki `raise` (P0001) `message`, oturum servisi `error_code`.
    static func error(status: Int, body: Data) -> BackendError {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        if let code = json["error_code"] as? String { return .rejected(code) }
        if json["code"] as? String == "P0001", let code = json["message"] as? String { return .rejected(code) }
        if let code = json["error"] as? String { return .rejected(code) }
        return .rejected("HTTP \(status)")
    }
}
