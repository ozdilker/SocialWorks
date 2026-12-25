import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SWCore
import SWMedia
@testable import SWPublishing

final class UploadTests: XCTestCase {
    private func image(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.6, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    private func png(_ w: Int, _ h: Int) -> Data {
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image(w, h), nil); CGImageDestinationFinalize(dest)
        return data as Data
    }

    func testImportConvertsToJpegAndLimitsSize() throws {
        let out = try XCTUnwrap(MediaPrep.jpeg(from: png(4000, 3000)))
        XCTAssertEqual(Array(out.prefix(2)), [0xFF, 0xD8])
        XCTAssertEqual(MediaPrep.size(of: out), CGSize(width: 1920, height: 1440))
        XCTAssertNil(MediaPrep.jpeg(from: Data([1, 2, 3])))
    }

    func testFeedFittingKeepsValidImagesAndPadsOthers() throws {
        let ok = try XCTUnwrap(MediaPrep.jpeg(from: png(1080, 1350)))
        XCTAssertEqual(MediaPrep.fitForInstagramFeed([ok]), [ok])
        for (w, h) in [(1080, 1920), (1920, 600), (999, 1777)] {
            let fitted = MediaPrep.fitForInstagramFeed([try XCTUnwrap(MediaPrep.jpeg(from: png(w, h)))])
            let s = try XCTUnwrap(MediaPrep.size(of: fitted[0]))
            XCTAssertTrue(MediaPrep.feedRatios.contains(s.width / s.height), "\(w)x\(h) → \(s)")
            XCTAssertGreaterThanOrEqual(s.width, CGFloat(min(w, 1920)) - 1) // kırpma yok
        }
        // Kaydırmalıda hepsi ilk görselin oranını alır.
        let wide = try XCTUnwrap(MediaPrep.jpeg(from: png(1600, 900)))
        let both = MediaPrep.fitForInstagramFeed([ok, wide])
        let s = try XCTUnwrap(MediaPrep.size(of: both[1]))
        XCTAssertEqual(s.width / s.height, 0.8, accuracy: 0.01)
    }

    func testVideoIsConvertedToMp4() async throws {
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("kaynak-\(UUID().uuidString.prefix(6)).mp4")
        try await ReelsEngine.makeVideo(frames: [image(540, 960)], secondsPerFrame: 3, fps: 10, size: CGSize(width: 540, height: 960), to: src)
        let out = try await MediaPrep.mp4(from: src)
        XCTAssertEqual(out.seconds, 3, accuracy: 0.2)
        XCTAssertGreaterThan(out.data.count, 1000)
    }

    func testPreflightForUploads() {
        func problems(_ kind: PublishKind, images: Int, video: Bool, seconds: Double = 10) -> [String] {
            var media = Array(repeating: MediaInfo(kind: .image, width: 1080, height: 1080), count: images)
            if video { media.append(MediaInfo(kind: .video, width: 1080, height: 1920, durationSeconds: seconds)) }
            return PublishPreflight.problems(platform: .instagram, kind: kind, media: media, hostReady: true)
        }
        XCTAssertTrue(problems(.feed, images: 3, video: false).isEmpty)
        XCTAssertTrue(problems(.story, images: 0, video: true).isEmpty)
        XCTAssertTrue(problems(.reels, images: 0, video: true).isEmpty)
        XCTAssertFalse(problems(.story, images: 2, video: false).isEmpty)
        XCTAssertFalse(problems(.story, images: 0, video: true, seconds: 90).isEmpty)
        XCTAssertFalse(problems(.reels, images: 0, video: true, seconds: 1).isEmpty)
    }
}
