// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SocialKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SWCore", targets: ["SWCore"]),
        .library(name: "SWAI", targets: ["SWAI"]),
        .library(name: "SWConnectors", targets: ["SWConnectors"]),
    ],
    targets: [
        // Modeller, platform kuralları, yayın öncesi kontrol. Arayüz ve ağ içermez.
        .target(name: "SWCore"),
        // Yapay zeka sağlayıcıları: Apple Intelligence (varsayılan), ileride Gemini/OpenAI (BYOK).
        .target(name: "SWAI", dependencies: ["SWCore"]),
        // Sunucu (Supabase) istemcisi ve hesap bağlama akışı.
        .target(name: "SWConnectors", dependencies: ["SWCore"]),
        .testTarget(name: "SWCoreTests", dependencies: ["SWCore"]),
    ],
    swiftLanguageModes: [.v5]
)
