import Foundation
import SwiftData
import SWCore

enum AppData {
    /// Uygulamanın veri deposu. Geliştirme derlemesinde `-demoData` ile açılırsa örnek müşterilerle dolu,
    /// diske yazılmayan bir depo kullanılır; gerçek veriye dokunmaz.
    @MainActor
    static func makeContainer() -> ModelContainer {
        let schema = Schema(SocialSchema.models)
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demoData") {
                let demo = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                try addDemoData(to: demo.mainContext)
                return demo
            }
            #endif
            return try ModelContainer(for: schema)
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
            planned.scheduledAt = Calendar.current.date(byAdding: .day, value: index + 1, to: .now)
            try planned.setTargets(accounts)
            context.insert(Post(client: client, caption: "Tarihi belli olmayan taslak"))
        }
        try context.save()
    }
    #endif
}
