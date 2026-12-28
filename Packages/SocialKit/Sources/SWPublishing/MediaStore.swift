import AVFoundation
import Foundation
import ImageIO
import SWCore

/// Gönderilere eklenen dosyaların cihazdaki klasörü. Dosyalar eklenirken yayına uygun JPEG/MP4 biçimine çevrilir.
public struct MediaStore: Sendable {
    /// Sunucunun dosya başına sınırı (Supabase ücretsiz plan: 50 MB).
    public static let maxUploadBytes = 50_000_000

    public let folder: URL

    public init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    public func url(for item: MediaItem) -> URL { folder.appending(path: item.fileName) }

    public func addImage(_ data: Data) throws -> MediaItem {
        guard let jpeg = MediaPrep.jpeg(from: data), let size = MediaPrep.size(of: jpeg) else {
            throw PublishError.invalid("Bu görsel açılamadı.")
        }
        let item = MediaItem(fileName: "\(UUID().uuidString).jpg", kind: .image, width: Int(size.width), height: Int(size.height))
        try jpeg.write(to: url(for: item), options: .atomic)
        return item
    }

    public func addVideo(from source: URL) async throws -> MediaItem {
        var item = MediaItem(fileName: "\(UUID().uuidString).mp4", kind: .video, width: 0, height: 0)
        let output = url(for: item)
        do {
            try await MediaPrep.exportMP4(from: source, to: output, maxBytes: Self.maxUploadBytes)
            let asset = AVURLAsset(url: output)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw PublishError.invalid("Bu dosyada video yok.") }
            let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
            let size = CGRect(origin: .zero, size: natural).applying(transform)
            item.width = Int(abs(size.width).rounded())
            item.height = Int(abs(size.height).rounded())
            item.durationSeconds = try await asset.load(.duration).seconds
            return item
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error is PublishError ? error : PublishError.invalid("Bu video açılamadı.")
        }
    }

    /// Gönderi kopyalanırken: iki gönderi aynı dosyayı paylaşmaz.
    public func duplicate(_ items: [MediaItem]) throws -> [MediaItem] {
        try items.map { item in
            var copy = item
            copy.id = UUID()
            copy.fileName = "\(copy.id.uuidString).\(url(for: item).pathExtension)"
            try FileManager.default.copyItem(at: url(for: item), to: url(for: copy))
            return copy
        }
    }

    /// Hiçbir gönderiye ait olmayan dosyaları siler. Yalnızca açılışta, düzenleme ekranı yokken çağrılır.
    public func removeUnused(keeping items: [MediaItem]) throws {
        let used = Set(items.map(\.fileName))
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !used.contains(name) {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    public func thumbnail(for item: MediaItem, maxPixel: Int = 400) async -> CGImage? {
        let url = url(for: item)
        if item.kind == .video {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
            return try? await generator.image(at: .zero).image
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                               kCGImageSourceThumbnailMaxPixelSize: maxPixel] as CFDictionary)
    }

    // MARK: Yükleme

    public struct Upload: Sendable, Equatable {
        public var url: URL
        public var kind: MediaInfo.Kind
        public var position: Int
        /// Doluysa dosya yalnızca bu platformda ortak dosyanın yerine geçer.
        public var platform: Platform?

        public var contentType: String { kind == .video ? "video/mp4" : "image/jpeg" }
    }

    /// Sunucuya gidecek dosyalar. Instagram akışına uymayan görsellerin kenar boşluklu eşi de eklenir;
    /// diğer platformlar özgün görseli alır.
    public func uploads(for items: [MediaItem], kind: PublishKind, platforms: Set<Platform>) throws -> [Upload] {
        var result = items.enumerated().map { Upload(url: url(for: $1), kind: $1.kind, position: $0) }
        guard result.allSatisfy({ FileManager.default.fileExists(atPath: $0.url.path) }) else {
            throw PublishError.invalid("Gönderinin dosyalarından biri bu cihazda bulunamadı. Yeniden ekle.")
        }
        guard kind == .feed, platforms.contains(.instagram), let first = items.first else { return result }
        let images = result.filter { $0.kind == .image }
        let originals = try images.map { try Data(contentsOf: $0.url) }
        let fitted = MediaPrep.fitForInstagramFeed(originals, ratio: CGFloat(first.info.aspectRatio))
        for (upload, (original, data)) in zip(images, zip(originals, fitted)) where data != original {
            guard let file = MediaPrep.temporaryFile(data, ext: "jpg") else { throw PublishError.invalid("Görsel hazırlanamadı.") }
            result.append(Upload(url: file, kind: .image, position: upload.position, platform: .instagram))
        }
        return result
    }
}
