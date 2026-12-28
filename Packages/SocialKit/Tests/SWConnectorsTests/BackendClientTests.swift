import Foundation
import Testing
@testable import SWConnectors

@Suite struct BackendClientTests {
    let backend = BackendClient(config: BackendConfig(projectURL: URL(string: "https://example.test")!, publishableKey: "pk"))

    @Test func enqueueCarriesClientAndLocalPostID() throws {
        var post = QueuedPost(clientRemoteID: "client-1", postID: UUID())
        post.targets = [("acc-1", "Merhaba")]
        post.media = [.init(path: "u/1.jpg", kind: "image", position: 0, platform: nil),
                      .init(path: "u/2.jpg", kind: "image", position: 0, platform: "instagram")]
        func body() throws -> [String: Any] {
            let request = try backend.enqueueRequest(post, userToken: "t")
            #expect(request.url?.path() == "/functions/v1/publish/enqueue")
            return try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        }
        let now = try body()
        #expect(now["client_id"] as? String == "client-1")
        #expect(now["local_post_id"] as? String == post.postID.uuidString)
        #expect(now["scheduled_at"] == nil)
        #expect((now["media"] as? [[String: Any]])?.map { $0["platform"] as? String } == [nil, "instagram"])
        post.scheduledAt = Date(timeIntervalSince1970: 0)
        #expect(try body()["scheduled_at"] as? String == "1970-01-01T00:00:00Z")
    }

    @Test func tokenGoesInHeaderNotURL() throws {
        let req = try backend.request("rest/v1/clients", query: ["id": "eq.1"], userToken: "gizli")
        #expect(req.url?.absoluteString == "https://example.test/rest/v1/clients?id=eq.1")
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer gizli")
    }

    @Test func parsesConnectCallback() throws {
        #expect(try ConnectResult(callback: URL(string: "socialworks://connected/?status=ok")!) == .connected)
        #expect(try ConnectResult(callback: URL(string: "socialworks://connected/?status=choose&choice=c1")!) == .choosePage(choiceID: "c1"))
        #expect(throws: BackendError.rejected("denied")) {
            try ConnectResult(callback: URL(string: "socialworks://connected/?status=error&reason=denied")!)
        }
    }

    @Test func readsReasonFromEveryServerPart() {
        func code(_ s: String) -> BackendError { BackendClient.error(status: 400, body: Data(s.utf8)) }
        #expect(code(#"{"error":"client_not_found"}"#) == .rejected("client_not_found"))
        #expect(code(#"{"code":"P0001","message":"client_limit_reached"}"#) == .rejected("client_limit_reached"))
        #expect(code(#"{"code":400,"error_code":"provider_disabled","msg":"x"}"#) == .rejected("provider_disabled"))
        #expect(code("<html>") == .rejected("HTTP 400"))
    }
}
