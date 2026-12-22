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
}
