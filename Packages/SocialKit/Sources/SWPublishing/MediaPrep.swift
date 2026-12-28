import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@preconcurrency import AVFoundation

/// Kullanıcının yüklediği dosyaları yayına uygun biçime getirir.
public enum MediaPrep {
    /// Instagram akış görselinin en-boy (genişlik/yükseklik) sınırları: 4:5 ile 1.91:1.
    public static let feedRatios: ClosedRange<CGFloat> = 0.8...1.91

    // MARK: Görsel

    /// HEIC/PNG/TIFF/JPEG → yönü düzeltilmiş, beyaz zeminli JPEG (uzun kenar en çok 1920).
    public static func jpeg(from data: Data, maxPixel: Int = 1920) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return canvas(img, width: img.width, height: img.height)
    }

    public static func size(of data: Data) -> CGSize? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return CGSize(width: img.width, height: img.height)
    }

    /// Instagram akışı için: ilk görselin oranı sınır içine çekilir, hepsi o orana kenar boşluğuyla
    /// sığdırılır (kırpma yok). Zaten uygunsa dosyaya dokunulmaz.
    /// `ratio`: kaydırmalı gönderinin ilk öğesi videoysa onun oranı.
    public static func fitForInstagramFeed(_ images: [Data], ratio: CGFloat? = nil) -> [Data] {
        guard let first = images.first, let s = size(of: first), s.height > 0 else { return images }
        let target = min(max(ratio ?? s.width / s.height, feedRatios.lowerBound), feedRatios.upperBound)
        return images.map { data in
            guard let sz = size(of: data), abs(sz.width / sz.height - target) > 0.005,
                  let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return data }
            var w = CGFloat(img.width), h = CGFloat(img.height)
            // Yukarı yuvarlama oranı sınırların içinde tutar (1.91 üstüne ya da 0.8 altına taşmaz).
            if w / h > target { h = (w / target).rounded(.up) } else { w = (h * target).rounded(.up) }
            return canvas(img, width: Int(w), height: Int(h)) ?? data
        }
    }

    private static func canvas(_ img: CGImage, width: Int, height: Int) -> Data? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: (width - img.width) / 2, y: (height - img.height) / 2, width: img.width, height: img.height))
        guard let out = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, out, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    // MARK: Video

    /// MOV/MP4 → H.264 MP4 (en çok 1080p), süresiyle birlikte.
    public static func mp4(from url: URL) async throws -> (data: Data, seconds: Double) {
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("yukleme-\(UUID().uuidString.prefix(8)).mp4")
        defer { try? FileManager.default.removeItem(at: out) }
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1920x1080) else {
            throw PublishError.invalid("Bu video dönüştürülemiyor.")
        }
        export.outputURL = out
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in export.exportAsynchronously { c.resume() } }
        guard export.status == .completed else {
            throw PublishError.invalid("Video dönüştürülemedi: \(export.error?.localizedDescription ?? "bilinmeyen hata")")
        }
        return (try Data(contentsOf: out), seconds)
    }

    /// MOV/MP4 → `output` konumunda H.264 MP4. `maxBytes` aşılırsa daha düşük çözünürlük denenir.
    public static func exportMP4(from url: URL, to output: URL, maxBytes: Int) async throws {
        let asset = AVURLAsset(url: url)
        for preset in [AVAssetExportPreset1920x1080, AVAssetExportPreset1280x720, AVAssetExportPreset960x540] {
            guard let export = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            export.shouldOptimizeForNetworkUse = true
            export.metadataItemFilter = .forSharing() // Konum bilgisi paylaşılmaz.
            try? FileManager.default.removeItem(at: output)
            try await export.export(to: output, as: .mp4)
            let bytes = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            if bytes <= maxBytes { return }
        }
        try? FileManager.default.removeItem(at: output)
        throw PublishError.invalid("Video, düşük çözünürlükte bile \(maxBytes / 1_000_000) MB sınırını aşıyor. Daha kısa bir video seç.")
    }

    public static func temporaryFile(_ data: Data, ext: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("socialworks-\(UUID().uuidString.prefix(8)).\(ext)")
        do { try data.write(to: url); return url } catch { return nil }
    }
}
