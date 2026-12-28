import ImageIO
import SwiftUI
import SwiftData
import SWCore
import SWPublishing
import UniformTypeIdentifiers

enum AppData {
    private static let isDemo: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-demoData")
        #else
        false
        #endif
    }()

    /// Gönderi dosyaları. Örnek veride geçici klasör kullanılır.
    static let media: MediaStore = {
        let parent = isDemo ? FileManager.default.temporaryDirectory.appending(path: "ornek-\(UUID().uuidString)") : URL.applicationSupportDirectory
        do { return try MediaStore(folder: parent.appending(path: "Media")) } catch { fatalError("Medya klasörü açılamadı: \(error)") }
    }()

    /// Uygulamanın veri deposu. Geliştirme derlemesinde `-demoData` ile açılırsa örnek müşterilerle dolu,
    /// diske yazılmayan bir depo kullanılır; gerçek veriye dokunmaz.
    @MainActor
    static func makeContainer() -> ModelContainer {
        let schema = Schema(SocialSchema.models)
        do {
            #if DEBUG
            if isDemo {
                let demo = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                try addDemoData(to: demo.mainContext)
                return demo
            }
            #endif
            let container = try ModelContainer(for: schema)
            // Vazgeçilen düzenlemelerden ve silinen gönderilerden kalan dosyalar.
            if let posts = try? container.mainContext.fetch(FetchDescriptor<Post>()) {
                try? media.removeUnused(keeping: posts.flatMap(\.media))
            }
            return container
        } catch {
            fatalError("Veri deposu açılamadı: \(error)")
        }
    }

    #if DEBUG
    @MainActor
    private static func addDemoData(to context: ModelContext) throws {
        let samples: [(String, ClientColor, [Platform], String)] = [
            ("Örnek Kahve", .orange, [.instagram, .facebook], "Yeni kahve menümüz yarın başlıyor."),
            ("Örnek Spor Kanalı", .blue, [.youtube, .instagram], "Haftanın antrenmanı yayında."),
        ]
        for (index, (name, color, platforms, caption)) in samples.enumerated() {
            let client = Client(name: name, color: color)
            context.insert(client)
            let accounts = platforms.map { SocialAccount(client: client, platform: $0, handle: "ornek\(index + 1)") }
            accounts.forEach(context.insert)
            let planned = Post(client: client, caption: caption)
            context.insert(planned)
            try planned.setTargets(accounts)
            planned.media = [try sampleImage(color.color, 1080, 1080), try sampleImage(Paper.accent, 1080, 1350)]
            planned.markSubmitted(at: Calendar.current.date(byAdding: .day, value: index + 1, to: .now))

            let finished = Post(client: client, caption: "Geçen haftanın özeti")
            context.insert(finished)
            try finished.setTargets(accounts)
            finished.media = [try sampleImage(Paper.heading, 1080, 1080)]
            finished.status = index == 0 ? .failed : .published
            finished.publishedAt = .now
            for (i, target) in (finished.targets ?? []).enumerated() {
                target.status = i == 0 && index == 0 ? .failed : .published
                if target.status == .failed { target.errorCode = "daily_limit" } else { target.permalink = "https://example.com" }
            }
            context.insert(Post(client: client, caption: "Tarihi belli olmayan taslak"))
        }
        try context.save()
    }

    @MainActor
    private static func sampleImage(_ color: Color, _ width: CGFloat, _ height: CGFloat) throws -> MediaItem {
        let view = ZStack {
            color
            Hills(level: 0.6, height: 0.1, waves: 1.2, phase: 1).fill(.white.opacity(0.35))
            Hills(level: 0.75, height: 0.1, waves: 1.6, phase: 3).fill(.white.opacity(0.35))
        }.frame(width: width, height: height)
        let data = NSMutableData()
        if let image = ImageRenderer(content: view).cgImage,
           let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(destination, image, nil)
            CGImageDestinationFinalize(destination)
        }
        return try media.addImage(data as Data)
    }
    #endif
}
