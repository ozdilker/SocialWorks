import Foundation
import SwiftData

/// Sunucudaki clients satırı.
public struct RemoteClient: Decodable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var color: String
    public var archivedAt: String?

    public init(id: String, name: String, color: String, archivedAt: String? = nil) {
        self.id = id; self.name = name; self.color = color; self.archivedAt = archivedAt
    }
}

/// Sunucudaki social_accounts satırı (erişim anahtarı içermez).
public struct RemoteAccount: Decodable, Sendable, Equatable {
    public var id: String
    public var clientId: String
    public var platform: String
    public var handle: String
    public var displayName: String
    public var status: String

    public init(id: String, clientId: String, platform: String, handle: String, displayName: String, status: String = "active") {
        self.id = id; self.clientId = clientId; self.platform = platform
        self.handle = handle; self.displayName = displayName; self.status = status
    }
}

/// Sunucudaki müşteri ve hesapları cihazdaki depoya işler. Taslaklar yalnızca cihazdadır ve silinmez.
public enum RemoteSync {
    public static func apply(clients remoteClients: [RemoteClient], accounts remoteAccounts: [RemoteAccount],
                             in context: ModelContext) throws {
        let local = try context.fetch(FetchDescriptor<Client>())
        let known = Set(remoteClients.map(\.id))
        // Sunucuda artık olmayan (ya da başka kullanıcıya ait) sayfa: içerik kalır, sunucu bağı kopar.
        for client in local where !client.remoteID.isEmpty && !known.contains(client.remoteID) { client.remoteID = "" }

        var byRemoteID: [String: Client] = [:]
        for remote in remoteClients {
            let client: Client
            if let match = local.first(where: { $0.remoteID == remote.id }) {
                client = match
            } else {
                client = Client(name: remote.name)
                client.remoteID = remote.id
                context.insert(client)
            }
            client.name = remote.name
            client.color = ClientColor(rawValue: remote.color) ?? .blue
            if remote.archivedAt == nil { client.archivedAt = nil } else if client.archivedAt == nil { client.archivedAt = .now }
            byRemoteID[remote.id] = client
        }

        let wanted = Dictionary(remoteAccounts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var present: Set<String> = []
        for account in try context.fetch(FetchDescriptor<SocialAccount>()) {
            guard let remote = wanted[account.remoteID], account.client?.remoteID == remote.clientId else {
                try remove(account, in: context)
                continue
            }
            account.handle = remote.handle
            account.displayName = remote.displayName
            account.needsReconnect = remote.status != "active"
            present.insert(remote.id)
        }
        for remote in remoteAccounts where !present.contains(remote.id) {
            guard let client = byRemoteID[remote.clientId], let platform = Platform(rawValue: remote.platform) else { continue }
            let account = SocialAccount(client: client, platform: platform, handle: remote.handle,
                                        displayName: remote.displayName, remoteID: remote.id)
            account.needsReconnect = remote.status != "active"
            context.insert(account)
        }
        try context.save()
    }

    /// Hesabı ve paylaşılmamış gönderilerdeki hedeflerini siler. Paylaşılmış gönderinin sonucu ve bağlantısı kalır.
    public static func remove(_ account: SocialAccount, in context: ModelContext) throws {
        let id = account.id
        for target in try context.fetch(FetchDescriptor<PostTarget>(predicate: #Predicate { $0.accountID == id }))
        where target.status != .published {
            context.delete(target)
        }
        context.delete(account)
    }
}
