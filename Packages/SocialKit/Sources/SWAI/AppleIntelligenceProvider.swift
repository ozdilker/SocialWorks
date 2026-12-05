import Foundation
import SWCore
#if canImport(FoundationModels)
import FoundationModels

@Generable
struct CaptionIdeas {
    @Guide(description: "Distinct caption options, each ready to post")
    var captions: [String]
}

/// Apple'ın cihazdaki dil modeli (Foundation Models). Ücretsiz, çevrimdışı, veri cihazdan çıkmaz.
public struct AppleIntelligenceProvider: AIProvider {
    public init() {}

    public var name: String { "Apple Intelligence" }

    public func availability() async -> Result<Void, AIError> {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .success(())
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return .failure(.unavailable("Bu cihaz Apple Intelligence'ı desteklemiyor."))
            case .appleIntelligenceNotEnabled:
                return .failure(.unavailable("Ayarlar'dan Apple Intelligence'ı aç."))
            case .modelNotReady:
                return .failure(.unavailable("Model indiriliyor, biraz sonra tekrar dene."))
            @unknown default:
                return .failure(.unavailable("Apple Intelligence şu an kullanılamıyor."))
            }
        }
    }

    public func suggestCaptions(brief: String, platform: Platform, count: Int) async throws -> [String] {
        if case .failure(let e) = await availability() { throw e }
        let session = LanguageModelSession(instructions: AIPrompts.instructions)
        let response = try await session.respond(
            to: AIPrompts.suggest(brief: brief, platform: platform, count: count),
            generating: CaptionIdeas.self
        )
        return Array(response.content.captions.prefix(count))
    }

    public func adapt(caption: String, to platform: Platform) async throws -> String {
        if case .failure(let e) = await availability() { throw e }
        let session = LanguageModelSession(instructions: AIPrompts.instructions)
        let response = try await session.respond(to: AIPrompts.adapt(caption: caption, platform: platform))
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
#endif
