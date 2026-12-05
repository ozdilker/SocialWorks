import XCTest
import SWCore
@testable import SWPublishing

/// Ağa çıkmadan istekleri yakalayan sahte sunucu.
final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, [String: Any]))?
    nonisolated(unsafe) static var log: [URLRequest] = []
    nonisolated(unsafe) static var bodies: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var body = request.httpBody
        if body == nil, let s = request.httpBodyStream {
            s.open(); var d = Data(); var buf = [UInt8](repeating: 0, count: 4096)
            while s.hasBytesAvailable { let n = s.read(&buf, maxLength: 4096); if n <= 0 { break }; d.append(buf, count: n) }
            s.close(); body = d
        }
        Self.log.append(request)
        Self.bodies.append(body.map { String(decoding: $0.prefix(2000), as: UTF8.self) } ?? "")
        let (code, json) = Self.handler?(request) ?? (200, [:])
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    static func reset() { handler = nil; log = []; bodies = [] }
}

struct FakeHost: MediaHosting {
    func upload(_ data: Data, name: String, contentType: String) async throws -> HostedMedia {
        HostedMedia(url: URL(string: "https://cdn.example/\(name)")!, objectPath: name)
    }
    func delete(_ items: [HostedMedia]) async {}
}

final class PublishTests: XCTestCase {
    private func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: c)
    }
    override func setUp() { MockURLProtocol.reset() }

    func testInstagramSingleImageFlow() async throws {
        MockURLProtocol.handler = { req in
            let path = req.url!.path
            if path.hasSuffix("/17841/media") { return (200, ["id": "C1"]) }
            if path.hasSuffix("/C1") { return (200, ["status_code": "FINISHED"]) }
            if path.hasSuffix("/media_publish") { return (200, ["id": "M1"]) }
            if path.hasSuffix("/M1") { return (200, ["permalink": "https://instagram.com/p/abc"]) }
            return (404, ["error": ["message": "beklenmeyen \(path)", "code": 1]])
        }
        let p = InstagramPublisher(token: "T", userID: "17841", host: FakeHost(), session: session(), pollInterval: 0)
        let r = try await p.publish(PublishJob(kind: .feed, images: [Data([1])], caption: "Merhaba #deneme"))
        XCTAssertEqual(r, PublishResult(remoteID: "M1", permalink: "https://instagram.com/p/abc"))
        let create = try XCTUnwrap(MockURLProtocol.bodies.first)
        XCTAssertTrue(create.contains("image_url=https://cdn.example/gonderi.jpg") || create.contains("image_url=https%3A//cdn.example/gonderi.jpg") || create.contains("image_url=https%3A%2F%2Fcdn.example%2Fgonderi.jpg"), create)
        XCTAssertTrue(create.contains("caption=Merhaba"), create)
        XCTAssertTrue(create.contains("access_token=T"))
        XCTAssertTrue(MockURLProtocol.log.contains { $0.url!.path.hasSuffix("/media_publish") })
    }

    func testInstagramCarouselCreatesChildrenThenParent() async throws {
        nonisolated(unsafe) var n = 0
        MockURLProtocol.handler = { req in
            let path = req.url!.path
            if path.hasSuffix("/media") { n += 1; return (200, ["id": "K\(n)"]) }
            if path.hasSuffix("/media_publish") { return (200, ["id": "M2"]) }
            if path.contains("/K") { return (200, ["status_code": "FINISHED"]) }
            return (200, ["permalink": ""])
        }
        let p = InstagramPublisher(token: "T", userID: "9", host: FakeHost(), session: session(), pollInterval: 0)
        _ = try await p.publish(PublishJob(kind: .feed, images: [Data([1]), Data([2]), Data([3])], caption: "x"))
        let creates = MockURLProtocol.bodies.enumerated().filter { MockURLProtocol.log[$0.offset].url!.path.hasSuffix("/media") }.map(\.element)
        XCTAssertEqual(creates.count, 4)
        XCTAssertTrue(creates[0].contains("is_carousel_item=true"))
        XCTAssertTrue(creates[3].contains("media_type=CAROUSEL"))
        XCTAssertTrue(creates[3].contains("children=K1"), creates[3])
    }

    func testInstagramRejectsScheduleAndMissingHost() async {
        let p = InstagramPublisher(token: "T", userID: "9", host: nil, session: session())
        do { _ = try await p.publish(PublishJob(kind: .feed, images: [Data([1])], caption: "")); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("Medya sunucusu")) }
        let q = InstagramPublisher(token: "T", userID: "9", host: FakeHost(), session: session())
        do { _ = try await q.publish(PublishJob(kind: .feed, images: [Data([1])], caption: "", scheduledAt: Date().addingTimeInterval(9999))); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("zamanlama")) }
    }

    func testApiErrorsAreMappedToTurkish() async {
        MockURLProtocol.handler = { _ in (400, ["error": ["message": "Invalid OAuth access token", "code": 190]]) }
        let p = InstagramPublisher(token: "bad", userID: "", host: nil, session: session())
        do { _ = try await p.verify(); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("süresi dolmuş"), error.localizedDescription) }
    }

    func testPersonalAccountIsRejected() async {
        MockURLProtocol.handler = { _ in (200, ["user_id": "5", "username": "x", "account_type": "PERSONAL"]) }
        do { _ = try await InstagramPublisher(token: "T", userID: "", host: nil, session: session()).verify(); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("Profesyonel")) }
    }

    func testFacebookSinglePhotoUsesMultipart() async throws {
        MockURLProtocol.handler = { req in
            if req.url!.path.hasSuffix("/photos") { return (200, ["id": "P1", "post_id": "PG_P1"]) }
            return (200, ["permalink_url": "/PG/posts/1"])
        }
        let f = FacebookPagePublisher(token: "T", pageID: "PG", session: session())
        let r = try await f.publish(PublishJob(kind: .feed, images: [Data([9])], caption: "Selam"))
        XCTAssertEqual(r.remoteID, "PG_P1")
        XCTAssertEqual(r.permalink, "https://www.facebook.com/PG/posts/1")
        XCTAssertTrue(MockURLProtocol.log[0].value(forHTTPHeaderField: "Content-Type")!.hasPrefix("multipart/form-data"))
        XCTAssertTrue(MockURLProtocol.bodies[0].contains("name=\"caption\""))
    }

    func testFacebookScheduleWindow() async {
        let f = FacebookPagePublisher(token: "T", pageID: "PG", session: session())
        do { _ = try await f.publish(PublishJob(kind: .feed, images: [Data([9])], caption: "", scheduledAt: Date().addingTimeInterval(60))); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("10 dakika")) }
    }

    func testPreflight() {
        let p = PublishPreflight.problems(platform: .instagram, kind: .feed, media: [], hostReady: false)
        XCTAssertGreaterThanOrEqual(p.count, 2)
        let portrait = MediaInfo(kind: .image, width: 1080, height: 1350)
        let ok = PublishPreflight.problems(platform: .instagram, kind: .feed, media: [portrait, portrait, portrait], hostReady: true)
        XCTAssertTrue(ok.isEmpty, "\(ok)")
        let story = MediaInfo(kind: .image, width: 1080, height: 1920)
        XCTAssertFalse(PublishPreflight.problems(platform: .facebook, kind: .story, media: [story], hostReady: false).isEmpty)
    }

    func testSupabaseHostRequests() {
        let h = SupabaseMediaHost(baseURL: URL(string: "https://p.supabase.co")!, bucket: "yayin", key: "K")
        let req = h.uploadRequest(path: "yayin/a.jpg", data: Data([1]), contentType: "image/jpeg")
        XCTAssertEqual(req.url?.absoluteString, "https://p.supabase.co/storage/v1/object/yayin/yayin/a.jpg")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer K")
        XCTAssertEqual(h.publicURL(path: "yayin/a.jpg").absoluteString, "https://p.supabase.co/storage/v1/object/public/yayin/yayin/a.jpg")
    }
}
