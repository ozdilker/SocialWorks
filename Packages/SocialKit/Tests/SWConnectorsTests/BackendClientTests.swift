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
        #expect(body["client_post_id"] == nil)
        #expect(body["scheduled_at"] == nil)
    }
}
