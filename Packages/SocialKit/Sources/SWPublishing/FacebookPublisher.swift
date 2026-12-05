import Foundation

/// Facebook Sayfası yayını (Pages API). Sayfa erişim anahtarı gerekir; dosya doğrudan yüklenir, medya sunucusu şart değil.
public struct FacebookPagePublisher: SocialPublisher {
    public var token: String
    public var pageID: String
    public var session: URLSession
    public var base = URL(string: "https://graph.facebook.com/\(GraphHTTP.version)")!

    public init(token: String, pageID: String, session: URLSession = .shared) {
        self.token = token; self.pageID = pageID; self.session = session
    }

    public struct Profile: Equatable, Sendable {
        public var pageID: String
        public var name: String
    }

    public func verify() async throws -> Profile {
        let (d, r) = try await session.data(for: GraphHTTP.get(base.appendingPathComponent(pageID),
                                                                ["fields": "id,name", "access_token": token]))
        let j = try GraphHTTP.decode(d, response: r)
        return Profile(pageID: (j["id"] as? String) ?? pageID, name: (j["name"] as? String) ?? "")
    }

    public func publish(_ job: PublishJob) async throws -> PublishResult {
        if job.kind == .story { throw PublishError.invalid("Facebook Sayfa hikâyesi bu sürümde desteklenmiyor.") }
        var common: [String: String] = ["access_token": token]
        if let when = job.scheduledAt {
            let secs = when.timeIntervalSinceNow
            guard secs >= 600, secs <= 30 * 86400 else { throw PublishError.invalid("Facebook zamanlaması 10 dakika ile 30 gün arasında olmalı.") }
            common["published"] = "false"
            common["scheduled_publish_time"] = String(Int(when.timeIntervalSince1970))
        }
        let id: String
        switch job.kind {
        case .reels:
            guard let v = job.video else { throw PublishError.invalid("Video yok.") }
            var f = common; f["description"] = job.caption
            let req = GraphHTTP.multipart(base.appendingPathComponent("\(pageID)/videos"), fields: f,
                                          files: [("source", "reels.mp4", "video/mp4", try Data(contentsOf: v))])
            id = try await send(req)
        case .feed, .story:
            guard !job.images.isEmpty else { throw PublishError.invalid("Yayınlanacak görsel yok.") }
            if job.images.count == 1 {
                var f = common; f["caption"] = job.caption
                let req = GraphHTTP.multipart(base.appendingPathComponent("\(pageID)/photos"), fields: f,
                                              files: [("source", "gonderi.jpg", "image/jpeg", job.images[0])])
                id = try await send(req)
            } else {
                var ids: [String] = []
                for (i, img) in job.images.enumerated() {
                    let req = GraphHTTP.multipart(base.appendingPathComponent("\(pageID)/photos"),
                                                  fields: ["access_token": token, "published": "false"],
                                                  files: [("source", "kare-\(i + 1).jpg", "image/jpeg", img)])
                    ids.append(try await send(req))
                }
                var f = common
                f["message"] = job.caption
                let attached = ids.map { "{\"media_fbid\":\"\($0)\"}" }
                for (i, a) in attached.enumerated() { f["attached_media[\(i)]"] = a }
                id = try await send(GraphHTTP.form(base.appendingPathComponent("\(pageID)/feed"), f))
            }
        }
        let link = await permalink(of: id)
        return PublishResult(remoteID: id, permalink: link)
    }

    private func send(_ req: URLRequest) async throws -> String {
        let (d, r) = try await session.data(for: req)
        let j = try GraphHTTP.decode(d, response: r)
        guard let id = (j["post_id"] as? String) ?? (j["id"] as? String) else { throw PublishError.other("Yanıtta gönderi kimliği yok.") }
        return id
    }

    private func permalink(of id: String) async -> String {
        guard let (d, r) = try? await session.data(for: GraphHTTP.get(base.appendingPathComponent(id),
                                                                        ["fields": "permalink_url", "access_token": token])),
              let j = try? GraphHTTP.decode(d, response: r) else { return "" }
        let p = (j["permalink_url"] as? String) ?? ""
        return p.hasPrefix("/") ? "https://www.facebook.com" + p : p
    }
}
