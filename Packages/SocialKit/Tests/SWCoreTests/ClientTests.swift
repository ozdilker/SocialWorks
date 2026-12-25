import Foundation
import SwiftData
import Testing
@testable import SWCore

@Suite struct ClientNameTests {
    @Test func trimsName() throws {
        #expect(try ClientName.validated("  Kahve Durağı \n", others: []) == "Kahve Durağı")
    }

    @Test func rejectsEmptyAndLong() {
        #expect(throws: ClientNameError.empty) { try ClientName.validated("  ", others: []) }
        #expect(throws: ClientNameError.tooLong) {
            try ClientName.validated(String(repeating: "a", count: 61), others: [])
        }
    }

    @Test func duplicateCheckUsesTurkishCase() {
        #expect(throws: ClientNameError.duplicate) { try ClientName.validated("IŞIK İnşaat", others: ["ışık inşaat"]) }
    }

    @Test func suggestsLeastUsedColor() {
        #expect(ClientColor.suggested(used: []) == .blue)
        #expect(ClientColor.suggested(used: [.blue, .purple]) == .pink)
        #expect(ClientColor.suggested(used: ClientColor.allCases + [.blue]) == .purple)
    }
}

@MainActor @Suite struct ClientModelTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(for: Schema(SocialSchema.models),
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeClient(_ name: String) -> (Client, SocialAccount) {
        let client = Client(name: name)
        context.insert(client)
        let account = SocialAccount(client: client, platform: .instagram, handle: name)
        context.insert(account)
        return (client, account)
    }

    @Test func rejectsAccountOfAnotherClient() throws {
        let (a, accountA) = makeClient("a")
        let (_, accountB) = makeClient("b")
        let post = Post(client: a)
        context.insert(post)
        try post.setTargets([accountA])
        #expect(throws: PostError.accountOfAnotherClient) { try post.setTargets([accountA, accountB]) }
        #expect(post.targets?.map(\.accountID) == [accountA.id])
    }

    @Test func changingTargetsKeepsExistingAndDeletesRemoved() throws {
        let (a, first) = makeClient("a")
        let second = SocialAccount(client: a, platform: .facebook, handle: "a2")
        context.insert(second)
        let post = Post(client: a)
        context.insert(post)
        try post.setTargets([first])
        post.targets?.first?.captionOverride = "özel"
        try post.setTargets([first, second])
        #expect(post.targets?.first { $0.accountID == first.id }?.captionOverride == "özel")
        try post.setTargets([second])
        try context.save()
        #expect(try context.fetch(FetchDescriptor<PostTarget>()).map(\.accountID) == [second.id])
    }

    @Test func deletingClientDeletesOnlyItsData() throws {
        let (a, accountA) = makeClient("a")
        let (b, accountB) = makeClient("b")
        for (client, account) in [(a, accountA), (b, accountB)] {
            let post = Post(client: client)
            context.insert(post)
            try post.setTargets([account])
        }
        try context.save()
        context.delete(a)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Client>()).map(\.name) == ["b"])
        #expect(try context.fetch(FetchDescriptor<SocialAccount>()).map(\.handle) == ["b"])
        #expect(try context.fetch(FetchDescriptor<Post>()).count == 1)
        #expect(try context.fetch(FetchDescriptor<PostTarget>()).map(\.accountID) == [accountB.id])
    }

    @Test func remoteSyncKeepsDraftsAndReplacesAccounts() throws {
        let (a, old) = makeClient("a")
        a.remoteID = "r1"
        old.remoteID = "eski"
        let gone = Client(name: "silinmiş")
        gone.remoteID = "r9"
        context.insert(gone)
        let post = Post(client: a, caption: "taslak")
        context.insert(post)
        try post.setTargets([old])
        try context.save()

        let clients = [RemoteClient(id: "r1", name: "A yeni", color: "green"),
                       RemoteClient(id: "r2", name: "Başka cihazdan", color: "red", archivedAt: "2026-12-22T00:00:00Z")]
        let accounts = [RemoteAccount(id: "h1", clientId: "r1", platform: "youtube", handle: "k", displayName: "K")]
        for _ in 0..<2 { try RemoteSync.apply(clients: clients, accounts: accounts, in: context) }

        #expect(a.name == "A yeni")
        #expect(a.accounts?.map(\.remoteID) == ["h1"])
        #expect(gone.remoteID.isEmpty)
        #expect(try context.fetch(FetchDescriptor<Client>()).count == 3)
        #expect(try context.fetch(FetchDescriptor<Post>()).map(\.caption) == ["taslak"])
        #expect(try context.fetch(FetchDescriptor<PostTarget>()).isEmpty)
    }
}
