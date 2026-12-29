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

    private func errors(_ platform: Platform, _ media: [MediaInfo], caption: String = "a", kind: PublishKind = .feed, title: String = "") -> Int {
        Preflight.check(caption: caption, media: media, for: platform, kind: kind, title: title).filter { $0.severity == .error }.count
    }
    private func video(_ seconds: Double) -> MediaInfo { MediaInfo(kind: .video, width: 1080, height: 1920, durationSeconds: seconds) }

    @Test func mixedMediaOnlyWhereSupported() {
        #expect(errors(.instagram, [square, video(10)]) == 0)
        #expect(errors(.threads, [square, video(10)]) == 0)
        #expect(errors(.facebook, [square, video(10)]) == 1)
        #expect(errors(.instagram, Array(repeating: square, count: 20)) == 0)
        #expect(errors(.instagram, Array(repeating: square, count: 21)) == 1)
        #expect(errors(.instagram, Array(repeating: square, count: 15) + Array(repeating: video(10), count: 6)) == 1)
    }

    @Test func storyAndReelsRules() {
        #expect(errors(.instagram, [square], kind: .story) == 0)
        #expect(errors(.instagram, [square, square], kind: .story) == 1)
        #expect(errors(.instagram, [video(61)], kind: .story) == 1)
        #expect(errors(.facebook, [square], kind: .story) == 1)
        #expect(errors(.facebook, [video(90)], kind: .reels) == 0)
        #expect(errors(.facebook, [video(91)], kind: .reels) == 1)
        #expect(errors(.instagram, [square], kind: .reels) == 1)
    }

    @Test func youtubeNeedsVideoAndTitle() {
        #expect(errors(.youtube, [video(30)], title: "Başlık") == 0)
        #expect(errors(.youtube, [video(30)], title: " ") == 1)
        #expect(errors(.youtube, [], title: "Başlık") == 1)
        #expect(errors(.youtube, [video(30)], title: "a < b") == 1)
        #expect(errors(.youtube, [video(30)], title: String(repeating: "a", count: 101)) == 1)
    }

    @Test func emptyPostIsRejected() {
        #expect(errors(.facebook, [], caption: "  ") == 1)
        #expect(errors(.threads, [], caption: "Merhaba") == 0)
    }

    @Test func threadsCountsEmojiAsBytes() {
        #expect(Preflight.length(of: "ışık 1", on: .threads) == 6)
        #expect(Preflight.length(of: "a😀", on: .threads) == 5)
        #expect(Preflight.length(of: "a❤️", on: .threads) == 7)
    }
}
