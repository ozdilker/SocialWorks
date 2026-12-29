import Foundation

/// Instagram API (Instagram Login). Profesyonel (Business/Creator) hesap gerekir.
/// Akış: medya kapsayıcısı oluştur → işlenmesini bekle → yayınla. Medya herkese açık adresten çekilir.
public struct InstagramPublisher: SocialPublisher {
    public var token: String
    public var userID: String
    public var host: MediaHosting?
    public var session: URLSession
    public var pollInterval: TimeInterval
    public var pollLimit: Int
    public var base = URL(string: "https://graph.instagram.com/\(GraphHTTP.version)")!

    public init(token: String, userID: String, host: MediaHosting?, session: URLSession = .shared,
                pollInterval: TimeInterval = 3, pollLimit: Int = 100) {
        self.token = token; self.userID = userID; self.host = host; self.session = session
        self.pollInterval = pollInterval; self.pollLimit = pollLimit
    }

    // MARK: Hesap

    public struct Profile: Equatable, Sendable {
        public var userID: String
        public var username: String
        public var accountType: String
    }

    public func verify() async throws -> Profile {
        let req = GraphHTTP.get(base.appendingPathComponent("me"),
                                ["fields": "user_id,username,account_type", "access_token": token])
        let (d, r) = try await session.data(for: req)
        let j = try GraphHTTP.decode(d, response: r)
        let id = (j["user_id"] as? String) ?? (j["user_id"] as? Int).map(String.init) ?? (j["id"] as? String) ?? ""
        guard !id.isEmpty else { throw PublishError.other("Hesap kimliği alınamadı.") }
        let type = (j["account_type"] as? String) ?? ""
        if type == "PERSONAL" { throw PublishError.invalid("Bu bir kişisel hesap. Yayın için Instagram'da Profesyonel hesaba (Creator ya da Business) geç.") }
        return Profile(userID: id, username: (j["username"] as? String) ?? "", accountType: type)
    }

    /// Uzun ömürlü anahtarı (60 gün) yeniler; anahtar en az 24 saatlik olmalı.
    public func refresh() async throws -> (token: String, expiresIn: Int) {
        let req = GraphHTTP.get(URL(string: "https://graph.instagram.com/refresh_access_token")!,
                                ["grant_type": "ig_refresh_token", "access_token": token])
        let (d, r) = try await session.data(for: req)
        let j = try GraphHTTP.decode(d, response: r)
        guard let t = j["access_token"] as? String else { throw PublishError.other("Yenileme yanıtında anahtar yok.") }
        return (t, (j["expires_in"] as? Int) ?? 60 * 24 * 3600)
    }

    // MARK: Yayın

    public func publish(_ job: PublishJob) async throws -> PublishResult {
        guard let host else { throw PublishError.notConfigured("Medya sunucusu ayarlı değil.") }
        if job.scheduledAt != nil { throw PublishError.invalid("Instagram API zamanlamayı desteklemez; zamanı gelince sunucu yayınlar.") }
        var hosted: [HostedMedia] = []
        defer { let h = hosted; Task { await host.delete(h) } }

        let creation: String
        switch job.kind {
        case .feed:
            guard !job.images.isEmpty else { throw PublishError.invalid("Yayınlanacak görsel yok.") }
            if job.images.count == 1 {
                let m = try await host.upload(job.images[0], name: "gonderi.jpg", contentType: "image/jpeg"); hosted.append(m)
                creation = try await createContainer(["image_url": m.url.absoluteString, "caption": job.caption])
                try await waitUntilReady(creation, video: false)
            } else {
                guard (2...10).contains(job.images.count) else { throw PublishError.invalid("Kaydırmalı gönderi 2–10 görsel olmalı.") }
                var children: [String] = []
                for (i, img) in job.images.enumerated() {
                    let m = try await host.upload(img, name: "kare-\(i + 1).jpg", contentType: "image/jpeg"); hosted.append(m)
                    let c = try await createContainer(["image_url": m.url.absoluteString, "is_carousel_item": "true"])
                    children.append(c)
                }
                for c in children { try await waitUntilReady(c, video: false) }
                creation = try await createContainer(["media_type": "CAROUSEL", "children": children.joined(separator: ","), "caption": job.caption])
                try await waitUntilReady(creation, video: false)
            }
        case .story:
            if let img = job.images.first {
                let m = try await host.upload(img, name: "hikaye.jpg", contentType: "image/jpeg"); hosted.append(m)
                creation = try await createContainer(["media_type": "STORIES", "image_url": m.url.absoluteString])
                try await waitUntilReady(creation, video: false)
            } else if let v = job.video {
                let m = try await host.upload(try Data(contentsOf: v), name: "hikaye.mp4", contentType: "video/mp4"); hosted.append(m)
                creation = try await createContainer(["media_type": "STORIES", "video_url": m.url.absoluteString])
                try await waitUntilReady(creation, video: true)
            } else {
                throw PublishError.invalid("Hikâye için görsel ya da video yok.")
            }
        case .reels:
            guard let v = job.video else { throw PublishError.invalid("Reels için video yok.") }
            let m = try await host.upload(try Data(contentsOf: v), name: "reels.mp4", contentType: "video/mp4"); hosted.append(m)
            creation = try await createContainer(["media_type": "REELS", "video_url": m.url.absoluteString,
                                                  "caption": job.caption, "share_to_feed": "true"])
            try await waitUntilReady(creation, video: true)
        }

        let pub = GraphHTTP.form(base.appendingPathComponent("\(userID)/media_publish"),
                                 ["creation_id": creation, "access_token": token])
        let (d, r) = try await session.data(for: pub)
        let j = try GraphHTTP.decode(d, response: r)
        guard let mediaID = j["id"] as? String else { throw PublishError.other("Yayın yanıtında kimlik yok.") }
        let link = await permalink(of: mediaID)
        return PublishResult(remoteID: mediaID, permalink: link)
    }

    func createContainer(_ fields: [String: String]) async throws -> String {
        var f = fields; f["access_token"] = token
        let (d, r) = try await session.data(for: GraphHTTP.form(base.appendingPathComponent("\(userID)/media"), f))
        let j = try GraphHTTP.decode(d, response: r)
        guard let id = j["id"] as? String else { throw PublishError.other("Kapsayıcı oluşturulamadı.") }
        return id
    }

    func waitUntilReady(_ container: String, video: Bool) async throws {
        for _ in 0..<pollLimit {
            let (d, r) = try await session.data(for: GraphHTTP.get(base.appendingPathComponent(container),
                                                                    ["fields": "status_code,status", "access_token": token]))
            let j = try GraphHTTP.decode(d, response: r)
            switch (j["status_code"] as? String) ?? "" {
            case "FINISHED", "PUBLISHED": return
            case "ERROR": throw PublishError.other("Instagram medyayı işleyemedi: \((j["status"] as? String) ?? "bilinmeyen hata")")
            case "EXPIRED": throw PublishError.other("Medya kapsayıcısının süresi doldu; tekrar dene.")
            default: try await Task.sleep(nanoseconds: UInt64(pollInterval * 1_000_000_000))
            }
        }
        throw PublishError.timeout("Instagram medyayı zamanında işleyemedi; birkaç dakika sonra tekrar dene.")
    }

    func permalink(of mediaID: String) async -> String {
        guard let (d, r) = try? await session.data(for: GraphHTTP.get(base.appendingPathComponent(mediaID),
                                                                        ["fields": "permalink", "access_token": token])),
              let j = try? GraphHTTP.decode(d, response: r) else { return "" }
        return (j["permalink"] as? String) ?? ""
    }
}
