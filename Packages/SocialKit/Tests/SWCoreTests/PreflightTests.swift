import Testing
@testable import SWCore

@Suite struct PreflightTests {
    let square = MediaInfo(kind: .image, width: 1080, height: 1080)

    @Test func instagramNeedsMedia() {
        let issues = Preflight.check(caption: "Merhaba", media: [], for: .instagram)
        #expect(issues.contains { $0.severity == .error })
    }

    @Test func instagramAcceptsSquareImage() {
        #expect(Preflight.check(caption: "Merhaba #test", media: [square], for: .instagram).isEmpty)
    }

    @Test func instagramWarnsOnStoryRatioInFeed() {
        let tall = MediaInfo(kind: .image, width: 1080, height: 1920)
        let issues = Preflight.check(caption: "", media: [tall], for: .instagram)
        #expect(issues.map(\.severity) == [.warning])
    }

    @Test func threadsCaptionLimit() {
        let long = String(repeating: "a", count: 501)
        #expect(Preflight.check(caption: long, media: [], for: .threads).contains { $0.severity == .error })
    }

    @Test func hashtagLimit() {
        let tags = (1...31).map { "#t\($0)" }.joined(separator: " ")
        #expect(Preflight.hashtagCount(in: tags) == 31)
        #expect(Preflight.check(caption: tags, media: [square], for: .instagram).contains { $0.message.contains("etiket") })
    }

    @Test func youtubeRejectsImages() {
        #expect(Preflight.check(caption: "", media: [square], for: .youtube).contains { $0.severity == .error })
    }

    @Test func mvpPlatforms() {
        #expect(Platform.allCases.filter(\.isAvailable) == [.instagram, .facebook, .threads, .youtube])
    }
}
