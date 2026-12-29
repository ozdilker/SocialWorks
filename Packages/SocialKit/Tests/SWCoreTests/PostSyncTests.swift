import Foundation
import SwiftData
import Testing
@testable import SWCore

@MainActor @Suite struct PostSyncTests {
    let container: ModelContainer
    let client: Client
    let instagram: SocialAccount
    let facebook: SocialAccount
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(for: Schema(SocialSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        client = Client(name: "Kahve")
        client.remoteID = "c1"
        container.mainContext.insert(client)
        instagram = SocialAccount(client: client, platform: .instagram, handle: "k", remoteID: "ig")
        facebook = SocialAccount(client: client, platform: .facebook, handle: "k", remoteID: "fb")
        container.mainContext.insert(instagram)
        container.mainContext.insert(facebook)
    }

    private func remote(_ id: UUID, at: String? = nil, client: String = "c1", _ targets: [(String, String, String)]) throws -> RemotePost {
        let rows = targets.map { ["accountId": $0.0, "caption": $0.1, "status": $0.2, "publishedAt": $0.2 == "published" ? "2026-12-28T10:00:01.123456+00:00" : nil] }
        let json: [String: Any?] = ["localPostId": id.uuidString, "clientId": client, "scheduledAt": at, "createdAt": "2026-12-28T09:00:00+00:00",
                                    "kind": "feed", "title": "", "privacy": "public", "madeForKids": false,
                                    "postMedia": [["position": 0], ["position": 0], ["position": 1]],
                                    "postTargets": rows.map { $0.compactMapValues { $0 } }]
        return try JSONDecoder().decode(RemotePost.self, from: JSONSerialization.data(withJSONObject: json.compactMapValues { $0 }))
    }

    @Test func followsQueueUntilPublished() throws {
        let post = Post(client: client, caption: "Ortak")
        context.insert(post)
        try post.setTargets([instagram, facebook])
        post.markSubmitted(at: nil)
        #expect(post.status == .publishing)

        try PostSync.apply([remote(post.id, [("ig", "Özel", "published"), ("fb", "Ortak", "queued")])], isComplete: true, in: context)
        #expect(post.status == .publishing)
        #expect(post.targets?.first { $0.accountID == instagram.id }?.caption == "Özel")
        #expect(post.targets?.first { $0.accountID == facebook.id }?.captionOverride == "")

        try PostSync.apply([remote(post.id, [("ig", "Özel", "published"), ("fb", "Ortak", "failed")])], isComplete: true, in: context)
        #expect(post.status == .failed)
        #expect(post.isPartlyPublished)
        try PostSync.apply([remote(post.id, [("ig", "Özel", "published"), ("fb", "Ortak", "published")])], isComplete: true, in: context)
        #expect(post.status == .published)
        #expect(post.publishedAt != nil)
    }

    @Test func importsPostFromAnotherDeviceOnce() throws {
        let id = UUID()
        let row = try remote(id, at: "2099-01-01T10:00:00+00:00", [("ig", "Metin", "queued")])
        for _ in 0..<2 { try PostSync.apply([row], isComplete: true, in: context) }
        let posts = try context.fetch(FetchDescriptor<Post>())
        #expect(posts.map(\.id) == [id])
        #expect(posts[0].status == .scheduled)
        #expect(posts[0].caption == "Metin")
        #expect(posts[0].remoteMediaCount == 2)
        #expect(posts[0].isMissingMedia)
    }

    @Test func missingRemotePostReturnsToDraftOnlyWhenListIsComplete() throws {
        let scheduled = Post(client: client), draft = Post(client: client), published = Post(client: client)
        [scheduled, draft, published].forEach(context.insert)
        scheduled.markSubmitted(at: .now + 3600)
        published.status = .published
        try PostSync.apply([], isComplete: false, in: context)
        #expect(scheduled.status == .scheduled)
        try PostSync.apply([], isComplete: true, in: context)
        #expect([scheduled.status, draft.status, published.status] == [.draft, .draft, .published])
        #expect(scheduled.scheduledAt != nil)
    }

    @Test func ignoresPostOfUnknownClient() throws {
        try PostSync.apply([remote(UUID(), client: "yok", [("ig", "", "queued")])], isComplete: true, in: context)
        #expect(try context.fetch(FetchDescriptor<Post>()).isEmpty)
    }

    @Test func removingAccountKeepsPublishedResult() throws {
        let done = Post(client: client), draft = Post(client: client)
        for post in [done, draft] { context.insert(post); try post.setTargets([instagram]) }
        done.targets?.first?.status = .published
        try RemoteSync.remove(instagram, in: context)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<PostTarget>()).map(\.status) == [.published])
    }

    @Test func parsesServerDates() {
        #expect(PostSync.date("2026-12-28T10:00:01.123456+00:00") != nil)
        #expect(PostSync.date("2026-12-28T10:00:01+00:00") != nil)
    }

    @Test func mediaSurvivesStorage() throws {
        let post = Post(client: client)
        context.insert(post)
        post.media = [MediaItem(fileName: "a.jpg", kind: .image, width: 10, height: 20)]
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Post>()).first?.media.map(\.fileName) == ["a.jpg"])
    }
}
