import Foundation
import Observation
import SwiftData
import SWConnectors
import SWCore
import SWPublishing

/// Sunucu oturumu ve sunucuya yansıyan işlemler. Müşteri sayfası sunucuda ilk hesap bağlanırken açılır;
/// o ana kadar sayfa ve taslaklar giriş yapmadan, yalnızca cihazda çalışır.
@MainActor @Observable
final class BackendStore {
    private let backend = BackendConfig.fromBundle().map { BackendClient(config: $0) }
    private(set) var session: AuthSession?
    private(set) var subscription: RemoteSubscription?
    /// Yayın durumu değişebilecek bir iş yapıldığında artar; `RootView` beklemeden yeniden eşitler.
    private(set) var pulse = 0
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
        subscription = nil
    }

    func sync(_ context: ModelContext) async throws {
        let (backend, token) = try await authorized()
        let started = pulse
        async let clients = backend.clients(userToken: token)
        async let accounts = backend.accounts(userToken: token)
        async let posts = backend.posts(userToken: token)
        async let subscription = backend.subscription(userToken: token)
        let result = try await (clients, accounts, posts, subscription)
        // Bu arada bir gönderi kuyruğa alındı ya da çıkarıldıysa okunan liste eskidir.
        guard started == pulse, isSignedIn else { return }
        self.subscription = result.3
        try RemoteSync.apply(clients: result.0, accounts: result.1, in: context)
        try PostSync.apply(result.2, isComplete: result.2.count < BackendClient.postPageSize, in: context)
    }

    // MARK: Paylaşım

    /// Gönderinin dosyalarını yükler ve sunucudaki kuyruğa alır. `date` nil ise hemen paylaşılır.
    /// Başarısız olursa gönderi taslak kalır.
    func publish(_ post: Post, at date: Date?, progress: (String) -> Void) async throws {
        _ = try await authorized()
        guard let client = post.client, !client.remoteID.isEmpty else { throw BackendError.rejected("client_not_found") }
        let accounts = Dictionary((client.accounts ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var queued = QueuedPost(clientRemoteID: client.remoteID, postID: post.id)
        for target in post.targets ?? [] {
            guard let account = accounts[target.accountID], !account.remoteID.isEmpty else { throw BackendError.rejected("account_not_found") }
            queued.targets.append((account.remoteID, target.caption))
        }
        queued.kind = post.kind
        queued.title = post.title
        queued.privacy = post.privacy
        queued.madeForKids = post.madeForKids
        queued.scheduledAt = date

        if !post.media.isEmpty { progress("Dosyalar hazırlanıyor…") }
        let store = AppData.media, items = post.media, kind = post.kind, platforms = Set((post.targets ?? []).map(\.platform))
        let uploads = try await Task.detached { try store.uploads(for: items, kind: kind, platforms: platforms) }.value
        for (index, upload) in uploads.enumerated() {
            progress("Dosyalar yükleniyor (\(index + 1)/\(uploads.count))…")
            let (backend, _) = try await authorized()
            guard let session else { throw BackendError.notSignedIn }
            let path = try await backend.upload(upload.url, contentType: upload.contentType, postID: post.id, session: session)
            queued.media.append(.init(path: path, kind: upload.kind.rawValue, position: upload.position, platform: upload.platform?.rawValue))
        }
        progress(date == nil ? "Paylaşılıyor…" : "Zamanlanıyor…")
        let (backend, token) = try await authorized()
        try await backend.enqueue(queued, userToken: token)
        pulse += 1
        post.markSubmitted(at: date)
        try post.modelContext?.save()
    }

    /// Yayını başlamamış gönderiyi kuyruktan çıkarır ve taslağa çevirir.
    func cancel(_ post: Post) async throws {
        try await perform(.cancel, post)
        post.returnToDraft()
        try post.modelContext?.save()
    }

    func retry(_ post: Post) async throws {
        try await perform(.retry, post)
        for target in post.targets ?? [] where target.status == .failed { target.status = .publishing }
        post.status = .publishing
        try post.modelContext?.save()
    }

    /// Gönderiyi uygulamadan ve kuyruktan siler. Platformlarda paylaşılmış olana dokunmaz.
    func delete(_ post: Post, context: ModelContext) async throws {
        switch post.status {
        case .draft: break
        case .scheduled: try await perform(.cancel, post)
        case .publishing, .published, .failed: try await perform(.forget, post)
        }
        context.delete(post)
        try context.save()
    }

    private func perform(_ action: BackendClient.PostAction, _ post: Post) async throws {
        let (backend, token) = try await authorized()
        try await backend.perform(action, postID: post.id, userToken: token)
        pulse += 1
    }

    // MARK: Abonelik ve hesap

    /// App Store işlemlerini sunucuya bildirir; paylaşım izni sunucudaki kayda göre verilir.
    func verify(transactions: [String]) async throws {
        let (backend, token) = try await authorized()
        try await backend.verify(transactions: transactions, userToken: token)
        subscription = try await backend.subscription(userToken: token)
    }

    /// Sunucudaki hesabı kalıcı olarak siler. Cihazdaki sayfalar ve taslaklar kalır, hesap bağlantıları kalkar.
    func deleteUser(authorizationCode: String?, context: ModelContext) async throws {
        let (backend, token) = try await authorized()
        try await backend.deleteUser(authorizationCode: authorizationCode, userToken: token)
        store(nil)
        subscription = nil
        pulse += 1
        try RemoteSync.apply(clients: [], accounts: [], in: context)
        try PostSync.apply([], isComplete: true, in: context)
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
