import XCTest
import AVFoundation
import SwiftUI
@testable import SWMedia

@MainActor
final class ReelsTests: XCTestCase {
    private func tmp(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("sw-reels-\(UUID().uuidString.prefix(6))-\(name)")
    }

    private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, size: CGSize) -> CGImage {
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1)); ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: size.width * 0.3, y: size.height * 0.4, width: size.width * 0.4, height: size.height * 0.2))
        return ctx.makeImage()!
    }

    /// 440 Hz'lik bir WAV dosyası.
    private func tone(seconds: Double) throws -> URL {
        let rate = 44100, n = Int(Double(rate) * seconds)
        var pcm = Data()
        for i in 0..<n {
            let v = Int16(sin(Double(i) * 2 * .pi * 440 / Double(rate)) * 8000)
            pcm.append(contentsOf: withUnsafeBytes(of: v.littleEndian) { Array($0) })
        }
        func le<T: FixedWidthInteger>(_ x: T) -> Data { withUnsafeBytes(of: x.littleEndian) { Data($0) } }
        var wav = Data("RIFF".utf8) + le(UInt32(36 + pcm.count)) + Data("WAVEfmt ".utf8) + le(UInt32(16)) + le(UInt16(1)) + le(UInt16(1))
        wav += le(UInt32(rate)) + le(UInt32(rate * 2)) + le(UInt16(2)) + le(UInt16(16)) + Data("data".utf8) + le(UInt32(pcm.count)) + pcm
        let url = tmp("ton.wav")
        try wav.write(to: url)
        return url
    }

    func testMotionAlternatesAndStaysInRange() {
        for i in 0..<4 {
            let a = ReelsEngine.motion(segment: i, progress: 0), b = ReelsEngine.motion(segment: i, progress: 1)
            XCTAssertEqual(a.zoom, i % 2 == 0 ? 1.0 : 1.06, accuracy: 1e-9)
            XCTAssertEqual(b.zoom, i % 2 == 0 ? 1.06 : 1.0, accuracy: 1e-9)
            XCTAssertLessThanOrEqual(abs(b.pan), 18)
        }
    }

    func testVideoHasExpectedSizeAndDuration() async throws {
        let size = CGSize(width: 270, height: 480)
        let frames = [solid(0.8, 0.2, 0.2, size: size), solid(0.2, 0.6, 0.3, size: size), solid(0.2, 0.3, 0.8, size: size)]
        let url = tmp("v.mp4")
        try await ReelsEngine.makeVideo(frames: frames, secondsPerFrame: 1.5, fps: 12, size: size, to: url)
        let asset = AVURLAsset(url: url)
        let dur = try await asset.load(.duration).seconds
        XCTAssertEqual(dur, 4.5, accuracy: 0.2)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let natural = try await track.load(.naturalSize)
        XCTAssertEqual(natural.width, 270)
        XCTAssertEqual(natural.height, 480)
        // Farklı slaytlardan alınan karelerin renkleri değişmeli.
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        func avgRed(_ t: Double) async throws -> Double {
            let img = try await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
            let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Double(ctx.data!.load(as: UInt8.self))
        }
        let first = try await avgRed(0.9), last = try await avgRed(3.9)
        XCTAssertGreaterThan(first, last + 40, "1. slayt kırmızı, 3. slayt mavi olmalı")
    }

    func testEmptyFramesThrow() async {
        do { try await ReelsEngine.makeVideo(frames: [], secondsPerFrame: 1, to: tmp("bos.mp4")); XCTFail() }
        catch { XCTAssertTrue(error is ReelsError) }
    }

    func testStopMotionVideo() async throws {
        let size = CGSize(width: 180, height: 320)
        let url = tmp("kolaj.mp4")
        try await ReelsEngine.makeVideo(frames: [solid(0.5, 0.2, 0.2, size: size), solid(0.2, 0.2, 0.5, size: size)],
                                        secondsPerFrame: 1, fps: 10, size: size, stopMotion: true, to: url)
        let dur = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertEqual(dur, 2.0, accuracy: 0.25)
    }

    func testMusicIsAddedAndTrimmedToVideoLength() async throws {
        let size = CGSize(width: 180, height: 320)
        let video = tmp("sessiz.mp4"), out = tmp("muzikli.mp4")
        try await ReelsEngine.makeVideo(frames: [solid(0.5, 0.5, 0.2, size: size), solid(0.2, 0.5, 0.5, size: size)],
                                        secondsPerFrame: 1, fps: 10, size: size, to: video)
        try await ReelsEngine.addMusic(video: video, music: try tone(seconds: 5), to: out)
        let asset = AVURLAsset(url: out)
        let dur = try await asset.load(.duration).seconds
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let vid = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(dur, 2.0, accuracy: 0.25, "müzik video süresine kırpılmalı")
        XCTAssertEqual(audio.count, 1)
        XCTAssertEqual(vid.count, 1)
    }

    func testRenderViewAtStorySize() throws {
        let img = try XCTUnwrap(ReelsEngine.render(Color.blue))
        XCTAssertEqual(img.width, 1080)
        XCTAssertEqual(img.height, 1920)
    }
}
