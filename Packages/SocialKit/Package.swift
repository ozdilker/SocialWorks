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
        .library(name: "SWPublishing", targets: ["SWPublishing"]),
        .library(name: "SWMedia", targets: ["SWMedia"]),
    ],
    targets: [
        // Modeller, platform kuralları, yayın öncesi kontrol, anahtar zinciri. Arayüz ve ağ içermez.
        .target(name: "SWCore"),
        // Yapay zeka sağlayıcıları: Apple Intelligence (varsayılan), ileride Gemini/OpenAI (BYOK).
        .target(name: "SWAI", dependencies: ["SWCore"]),
        // Sunucu (Supabase) istemcisi ve hesap bağlama akışı.
        .target(name: "SWConnectors", dependencies: ["SWCore"]),
        // Cihazdan doğrudan yayın (Instagram/Facebook Graph API) ve medya hazırlama: yerel/geliştirme yedeği.
        // Üretimde yayın sunucu tarafında yapılır.
        .target(name: "SWPublishing", dependencies: ["SWCore"]),
        // Görsel karelerden Reels videosu (AVFoundation) ve müzik ekleme.
        .target(name: "SWMedia"),
        .testTarget(name: "SWCoreTests", dependencies: ["SWCore"]),
        .testTarget(name: "SWConnectorsTests", dependencies: ["SWConnectors"]),
        .testTarget(name: "SWPublishingTests", dependencies: ["SWPublishing", "SWMedia"]),
        .testTarget(name: "SWMediaTests", dependencies: ["SWMedia"]),
    ],
    swiftLanguageModes: [.v5]
)
