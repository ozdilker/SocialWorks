import Foundation
import Observation
import SwiftData
import SWConnectors
import SWCore

/// Sunucu oturumu ve sunucuya yansıyan işlemler. Müşteri sayfası sunucuda ilk hesap bağlanırken açılır;
/// o ana kadar sayfa ve taslaklar giriş yapmadan, yalnızca cihazda çalışır.
@MainActor @Observable
final class BackendStore {
    private let backend = BackendConfig.fromBundle().map { BackendClient(config: $0) }
    private(set) var session: AuthSession?
    private var refreshing: Task<AuthSession, Error>?

    var isSignedIn: Bool { session != nil }

    init() {
        let saved = KeychainStore.load(account: KeychainStore.sessionAccount)
        session = try? JSONDecoder().decode(AuthSession.self, from: Data(saved.utf8))
    }

    private func store(_ new: AuthSession?) {
        session = new
        let text = new.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        KeychainStore.save(text, account: KeychainStore.sessionAccount)
    }

    /// Geçerli oturum anahtarı; süresi dolmak üzereyse yeniler. Eşzamanlı çağrılar tek yenilemeyi paylaşır.
    private func authorized() async throws -> (BackendClient, String) {
        guard let backend else { throw BackendError.notConfigured }
        guard let session else { throw BackendError.notSignedIn }
        guard session.needsRefresh else { return (backend, session.accessToken) }
        let task = refreshing ?? Task { try await backend.refresh(session) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let fresh = try await task.value
            store(fresh)
            return (backend, fresh.accessToken)
        } catch let error as BackendError {
            store(nil) // Yenileme reddedildi: oturum artık geçersiz. Ağ hatasında oturum korunur.
            throw error == .notConfigured ? error : BackendError.notSignedIn
        }
    }

    func signIn(appleIDToken: String, nonce: String, context: ModelContext) async throws {
        guard let backend else { throw BackendError.notConfigured }
        store(try await backend.signIn(appleIDToken: appleIDToken, nonce: nonce))
        try await sync(context)
    }

    func signOut() async {
        if let (backend, token) = try? await authorized() { try? await backend.signOut(userToken: token) }
        store(nil)
    }

    func sync(_ context: ModelContext) async throws {
        let (backend, token) = try await authorized()
        async let clients = backend.clients(userToken: token)
        async let accounts = backend.accounts(userToken: token)
        try await RemoteSync.apply(clients: clients, accounts: accounts, in: context)
    }

    // MARK: Müşteri sayfası

    func rename(_ client: Client, to name: String, color: ClientColor) async throws {
        if !client.remoteID.isEmpty {
            let (backend, token) = try await authorized()
            try await backend.updateClient(id: client.remoteID, name: name, color: color.rawValue, userToken: token)
        }
        client.name = name
        client.color = color
        try client.modelContext?.save()
    }

    func setArchived(_ client: Client, _ archived: Bool) async throws {
        if !client.remoteID.isEmpty {
            let (backend, token) = try await authorized()
            try await backend.setArchived(id: client.remoteID, archived, userToken: token)
        }
        client.archivedAt = archived ? .now : nil
        try client.modelContext?.save()
    }

    /// Önce sunucudan silinir; başarısız olursa cihazdaki sayfa da kalır, böylece anahtarlar sunucuda unutulmaz.
    func deleteRemote(_ client: Client) async throws {
        guard !client.remoteID.isEmpty else { return }
        let (backend, token) = try await authorized()
        try await backend.deleteClient(id: client.remoteID, userToken: token)
    }

    // MARK: Hesaplar

    func startConnect(_ platform: Platform, for client: Client) async throws -> URL {
        let (backend, token) = try await authorized()
        if client.remoteID.isEmpty {
            client.remoteID = try await backend.createClient(name: client.name, color: client.colorRaw, userToken: token).id
            try client.modelContext?.save()
        }
        return try await backend.startConnect(platform: platform, clientRemoteID: client.remoteID, userToken: token)
    }

    func pageOptions(choiceID: String) async throws -> [PageOption] {
        let (backend, token) = try await authorized()
        return try await backend.pageOptions(choiceID: choiceID, userToken: token)
    }

    func choosePage(choiceID: String, pageID: String) async throws {
        let (backend, token) = try await authorized()
        try await backend.choosePage(choiceID: choiceID, pageID: pageID, userToken: token)
    }

    func disconnect(_ account: SocialAccount, context: ModelContext) async throws {
        if !account.remoteID.isEmpty {
            let (backend, token) = try await authorized()
            try await backend.deleteAccount(id: account.remoteID, userToken: token)
        }
        try RemoteSync.remove(account, in: context)
        try context.save()
    }
}
