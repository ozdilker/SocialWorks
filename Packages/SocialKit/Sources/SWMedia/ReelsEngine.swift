import SwiftUI
@preconcurrency import AVFoundation
import CoreVideo

public enum ReelsError: LocalizedError {
    case noFrames, writer(String), music(String)
    public var errorDescription: String? {
        switch self {
        case .noFrames: return "Videoya çevrilecek kare yok."
        case .writer(let m): return "Video yazılamadı: \(m)"
        case .music(let m): return "Müzik eklenemedi: \(m)"
        }
    }
}

/// Görsel karelerden Reels videosu üretir: her kare yavaş yakınlaşma/uzaklaşma ve çapraz geçişle bir slayt olur.
public enum ReelsEngine {
    /// Reels/hikâye boyutu (9:16).
    public static let storySize = CGSize(width: 1080, height: 1920)

    // MARK: Kareler

    /// Bir SwiftUI görünümünü slayt karesi olarak çizer.
    @MainActor
    public static func render<V: View>(_ view: V, size: CGSize = storySize) -> CGImage? {
        let r = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        r.scale = 1
        r.proposedSize = ProposedViewSize(size)
        return r.cgImage
    }

    // MARK: Video

    static func draw(_ img: CGImage, in ctx: CGContext, size: CGSize, zoom: CGFloat, pan: CGFloat, alpha: CGFloat, tilt: CGFloat = 0) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        if tilt != 0 {
            ctx.translateBy(x: size.width / 2, y: size.height / 2); ctx.rotate(by: tilt); ctx.translateBy(x: -size.width / 2, y: -size.height / 2)
        }
        let w = size.width * zoom, h = size.height * zoom
        ctx.draw(img, in: CGRect(x: (size.width - w) / 2 + pan, y: (size.height - h) / 2, width: w, height: h))
        ctx.restoreGState()
    }

    /// Slayt i için, yerel ilerleme p (0...1) anındaki yakınlaşma ve kaydırma.
    public static func motion(segment i: Int, progress p: Double) -> (zoom: CGFloat, pan: CGFloat) {
        let zoomIn = i % 2 == 0
        let zoom = zoomIn ? 1 + 0.06 * p : 1.06 - 0.06 * p
        let pan = (i % 2 == 0 ? -1.0 : 1.0) * 18 * p
        return (CGFloat(zoom), CGFloat(pan))
    }

    /// `stopMotion`: hareket saniyede 8 adım, her adımda kare hafifçe titrer (kolaj etkisi).
    public static func makeVideo(frames: [CGImage], secondsPerFrame: Double, fps: Int = 30,
                                 size: CGSize = storySize, stopMotion: Bool = false, to url: URL) async throws {
        guard !frames.isEmpty else { throw ReelsError.noFrames }
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(size.width * size.height * 4),
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)
        ])
        guard writer.canAdd(input) else { throw ReelsError.writer("giriş eklenemedi") }
        writer.add(input)
        guard writer.startWriting() else { throw ReelsError.writer(writer.error?.localizedDescription ?? "başlatılamadı") }
        writer.startSession(atSourceTime: .zero)

        let fade = min(0.5, secondsPerFrame / 3)
        let count = Int((Double(frames.count) * secondsPerFrame * Double(fps)).rounded())
        let space = CGColorSpaceCreateDeviceRGB()
        for f in 0..<count {
            let t = Double(f) / Double(fps)
            let seg = min(Int(t / secondsPerFrame), frames.count - 1)
            let local = t - Double(seg) * secondsPerFrame
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 4_000_000) }
            guard let pool = adaptor.pixelBufferPool else { throw ReelsError.writer("arabellek havuzu yok") }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let buffer = pb else { throw ReelsError.writer("arabellek oluşturulamadı") }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                   bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                ctx.setFillColor(CGColor(gray: 0, alpha: 1))
                ctx.fill(CGRect(origin: .zero, size: size))
                let step = stopMotion ? Int(local * 8) : 0
                let lp = stopMotion ? Double(step) / 8 : local
                func jitter(_ k: Int) -> (pan: CGFloat, tilt: CGFloat) {
                    guard stopMotion else { return (0, 0) }
                    var r = SeededRandom(seed: UInt64(k * 977 + 13))
                    return ((r.next() - 0.5) * 10, (r.next() - 0.5) * 0.008)
                }
                if seg > 0 && local < fade {
                    let prev = motion(segment: seg - 1, progress: 1)
                    let pj = jitter(seg * 100 + 99)
                    draw(frames[seg - 1], in: ctx, size: size, zoom: prev.zoom, pan: prev.pan + pj.pan, alpha: 1, tilt: pj.tilt)
                    let m = motion(segment: seg, progress: lp / secondsPerFrame)
                    let j = jitter(seg * 100 + step)
                    draw(frames[seg], in: ctx, size: size, zoom: m.zoom, pan: m.pan + j.pan, alpha: CGFloat(local / fade), tilt: j.tilt)
                } else {
                    let m = motion(segment: seg, progress: lp / secondsPerFrame)
                    let j = jitter(seg * 100 + step)
                    draw(frames[seg], in: ctx, size: size, zoom: m.zoom, pan: m.pan + j.pan, alpha: 1, tilt: j.tilt)
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            if !adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(f), timescale: Int32(fps))) {
                throw ReelsError.writer(writer.error?.localizedDescription ?? "kare eklenemedi")
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw ReelsError.writer(writer.error?.localizedDescription ?? "tamamlanamadı") }
    }

    // MARK: Müzik

    /// Müziği videoya ekler: video süresine kırpılır, son 1,5 saniyede kısılır.
    public static func addMusic(video: URL, music: URL, to output: URL) async throws {
        try? FileManager.default.removeItem(at: output)
        let vAsset = AVURLAsset(url: video), aAsset = AVURLAsset(url: music)
        guard let vTrack = try await vAsset.loadTracks(withMediaType: .video).first else { throw ReelsError.music("video izi yok") }
        guard let aTrack = try await aAsset.loadTracks(withMediaType: .audio).first else { throw ReelsError.music("dosyada ses yok") }
        let vDur = try await vAsset.load(.duration)
        let aDur = try await aAsset.load(.duration)
        let comp = AVMutableComposition()
        guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ReelsError.music("kompozisyon oluşturulamadı")
        }
        try cv.insertTimeRange(CMTimeRange(start: .zero, duration: vDur), of: vTrack, at: .zero)
        let used = CMTimeMinimum(vDur, aDur)
        try ca.insertTimeRange(CMTimeRange(start: .zero, duration: used), of: aTrack, at: .zero)
        let params = AVMutableAudioMixInputParameters(track: ca)
        let fadeLen = CMTime(seconds: 1.5, preferredTimescale: 600)
        let start = CMTimeMaximum(.zero, CMTimeSubtract(used, fadeLen))
        params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: start, end: used))
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else {
            throw ReelsError.music("dışa aktarıcı oluşturulamadı")
        }
        export.outputURL = output
        export.outputFileType = .mp4
        export.audioMix = mix
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in export.exportAsynchronously { c.resume() } }
        guard export.status == .completed else { throw ReelsError.music(export.error?.localizedDescription ?? "dışa aktarılamadı") }
    }
}

/// Tekrarlanabilir sözde rastgele sayı (durdur-çek titremesi için).
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((state >> 33) % 1_000_000) / 1_000_000
    }
}
