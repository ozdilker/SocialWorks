import Foundation
import SwiftData

/// Sunucudaki posts satırı, hedefleriyle birlikte.
public struct RemotePost: Decodable, Sendable {
    public struct Media: Decodable, Sendable { public var position: Int }
    public struct Target: Decodable, Sendable {
        public var accountId: String
        public var caption: String
        public var status: String
        public var errorCode: String?
        public var lastError: String?
        public var permalink: String?
        public var publishedAt: String?
    }

    public var localPostId: UUID
    public var clientId: String
    public var scheduledAt: String?
    public var createdAt: String
    public var kind: String
    public var title: String
    public var privacy: String
    public var madeForKids: Bool
    public var postMedia: [Media]
    public var postTargets: [Target]
}

/// Yayın kuyruğunun durumunu cihaza işler. Taslaklar cihaza, kuyruktaki ve sonuçlanmış gönderiler sunucuya aittir.
public enum PostSync {
    /// - Parameter isComplete: liste sunucudaki tüm gönderileri içeriyorsa true. O zaman listede olmayan
    ///   planlı gönderi başka cihazda iptal edilmiş demektir ve taslağa döner.
    public static func apply(_ remotePosts: [RemotePost], isComplete: Bool, in context: ModelContext) throws {
        let local = Dictionary(try context.fetch(FetchDescriptor<Post>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let clients = Dictionary(try context.fetch(FetchDescriptor<Client>()).filter { !$0.remoteID.isEmpty }.map { ($0.remoteID, $0) },
                                 uniquingKeysWith: { a, _ in a })
        for remote in remotePosts {
            guard let client = clients[remote.clientId] else { continue }
            let accounts = Dictionary((client.accounts ?? []).map { ($0.remoteID, $0) }, uniquingKeysWith: { a, _ in a })
            let post: Post
            if let known = local[remote.localPostId] {
                guard known.client?.id == client.id else { continue }
                post = known
            } else {
                post = Post(client: client)
                post.id = remote.localPostId
                post.createdAt = date(remote.createdAt) ?? .now
                context.insert(post)
            }
            let captions = remote.postTargets.map(\.caption)
            // Ortak metin cihazda biliniyorsa korunur; yoksa ilk hesabın metni ortak kabul edilir.
            if local[remote.localPostId] == nil { post.caption = captions.first ?? "" }
            post.kindRaw = remote.kind
            post.title = remote.title
            post.privacyRaw = remote.privacy
            post.madeForKids = remote.madeForKids
            post.scheduledAt = remote.scheduledAt.flatMap(date)
            post.remoteMediaCount = Set(remote.postMedia.map(\.position)).count

            try post.setTargets(remote.postTargets.compactMap { accounts[$0.accountId] })
            for row in remote.postTargets {
                guard let account = accounts[row.accountId], let target = post.targets?.first(where: { $0.accountID == account.id }) else { continue }
                target.captionOverride = row.caption == post.caption ? "" : row.caption
                target.status = status(row.status, scheduledAt: post.scheduledAt)
                target.errorCode = row.errorCode ?? ""
                target.errorMessage = row.lastError ?? ""
                target.permalink = row.permalink ?? ""
            }
            post.publishedAt = remote.postTargets.compactMap { $0.publishedAt.flatMap(date) }.max()
            post.status = summary(remote.postTargets.map { status($0.status, scheduledAt: post.scheduledAt) }) ?? post.status
        }
        if isComplete {
            let known = Set(remotePosts.map(\.localPostId))
            for post in local.values where [.scheduled, .publishing].contains(post.status) && !known.contains(post.id) { post.returnToDraft() }
        }
        try context.save()
    }

    static func status(_ remote: String, scheduledAt: Date?) -> PostStatus {
        switch remote {
        case "published": .published
        case "failed": .failed
        case "queued" where (scheduledAt ?? .distantPast) > .now: .scheduled
        default: .publishing
        }
    }

    /// Hedeflerin ortak durumu: süren varsa süren, yoksa başarısız, yoksa yayınlanmış.
    static func summary(_ targets: [PostStatus]) -> PostStatus? {
        [.publishing, .scheduled, .failed, .published].first(where: targets.contains)
    }

    static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle()))
    }
}

extension Post {
    /// Kuyruktan çıkan gönderi yeniden düzenlenebilir taslak olur; tarihi korunur.
    public func returnToDraft() {
        status = .draft
        publishedAt = nil
        for target in targets ?? [] {
            target.status = .draft
            target.errorCode = ""
            target.errorMessage = ""
            target.permalink = ""
        }
    }

    /// Sunucu gönderiyi kabul ettikten sonra, ilk eşitleme gelene kadarki durum.
    public func markSubmitted(at date: Date?) {
        scheduledAt = date
        status = date == nil ? .publishing : .scheduled
        for target in targets ?? [] { target.status = status; target.errorCode = ""; target.errorMessage = "" }
    }
}
