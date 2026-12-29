import CoreGraphics
import Foundation
import ImageIO
import SWCore
import Testing
import UniformTypeIdentifiers
@testable import SWPublishing

@Suite struct MediaStoreTests {
    let store: MediaStore

    init() throws { store = try MediaStore(folder: FileManager.default.temporaryDirectory.appending(path: "medya-\(UUID().uuidString)")) }

    private func png(_ width: Int, _ height: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    @Test func storesImageAsJPEG() async throws {
        let item = try store.addImage(png(400, 500))
        #expect(item.width == 400 && item.height == 500)
        #expect(try Data(contentsOf: store.url(for: item)).prefix(2) == Data([0xFF, 0xD8]))
        let thumbnail = try #require(await store.thumbnail(for: item, maxPixel: 100))
        #expect(thumbnail.height == 100)
        #expect(throws: (any Error).self) { try store.addImage(Data("metin".utf8)) }
    }

    @Test func instagramGetsPaddedCopyOnlyWhenNeeded() throws {
        let square = try store.addImage(png(500, 500)), tall = try store.addImage(png(300, 900))
        func summary(_ items: [MediaItem], _ kind: PublishKind = .feed, _ platforms: Set<Platform> = [.instagram, .facebook]) throws -> [String] {
            try store.uploads(for: items, kind: kind, platforms: platforms).map { "\($0.position)\($0.platform?.rawValue ?? "")" }
        }
        #expect(try summary([square]) == ["0"])
        #expect(try summary([square, tall]) == ["0", "1", "1instagram"])
        #expect(try summary([tall], .story) == ["0"])
        #expect(try summary([tall], .feed, [.facebook]) == ["0"])
        let padded = try #require(store.uploads(for: [square, tall], kind: .feed, platforms: [.instagram]).last)
        let size = try #require(MediaPrep.size(of: Data(contentsOf: padded.url)))
        #expect(Int(size.width) == Int(size.height))
    }

    @Test func cleansUnusedAndDuplicates() throws {
        let kept = try store.addImage(png(10, 10)), unused = try store.addImage(png(10, 10))
        let copy = try store.duplicate([kept])
        try store.removeUnused(keeping: [kept] + copy)
        #expect(FileManager.default.fileExists(atPath: store.url(for: kept).path))
        #expect(FileManager.default.fileExists(atPath: store.url(for: copy[0]).path))
        #expect(!FileManager.default.fileExists(atPath: store.url(for: unused).path))
        #expect(throws: (any Error).self) { try store.uploads(for: [unused], kind: .feed, platforms: []) }
    }
}
