import Foundation
import Testing
@testable import SWConnectors

@Suite struct BackendClientTests {
    let backend = BackendClient(config: BackendConfig(projectURL: URL(string: "https://example.test")!, publishableKey: "pk"))

    @Test func enqueueCarriesClientAndLocalPostID() throws {
        let post = UUID()
        let req = try backend.enqueueRequest(clientRemoteID: "client-1", postID: post, targets: [("acc-1", "Merhaba")],
                                             mediaPaths: [], scheduledAt: nil, userToken: "t")
        let body = try #require(JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any])
        #expect(body["client_id"] as? String == "client-1")
        #expect(body["local_post_id"] as? String == post.uuidString)
        #expect(body["scheduled_at"] == nil)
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
