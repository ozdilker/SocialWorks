import SwiftUI
import SWCore
import SWAI

/// Gönderi düzenleyici (iskelet): metin, platform seçimi, yayın öncesi kontrol, yapay zeka önerisi.
struct ComposerView: View {
    @State private var caption = ""
    @State private var brief = ""
    @State private var selected: Set<Platform> = [.instagram, .facebook]
    @State private var suggestions: [String] = []
    @State private var aiMessage: String?
    @State private var isWorking = false

    private let ai: any AIProvider = AppleIntelligenceProvider()

    private var issues: [PreflightIssue] {
        Platform.allCases.filter(selected.contains).flatMap {
            Preflight.check(caption: caption, media: [], for: $0)
        }
    }

    var body: some View {
        Form {
            SwiftUI.Section("Metin") {
                TextEditor(text: $caption)
                    .frame(minHeight: 140)
                Text("\(caption.count) karakter").font(.caption).foregroundStyle(.secondary)
            }

            SwiftUI.Section("Yapay zeka ile öner") {
                TextField("Konu (ör. yeni kahve menüsü tanıtımı)", text: $brief)
                Button {
                    Task { await suggest() }
                } label: {
                    Label(isWorking ? "Hazırlanıyor…" : "3 öneri getir", systemImage: "sparkles")
                }
                .disabled(brief.isEmpty || isWorking)
                if let aiMessage { Text(aiMessage).font(.callout).foregroundStyle(.secondary) }
                ForEach(suggestions, id: \.self) { s in
                    Button { caption = s } label: { Text(s).multilineTextAlignment(.leading) }
                        .buttonStyle(.plain)
                }
            }

            SwiftUI.Section("Platformlar") {
                ForEach(Platform.allCases) { p in
                    Toggle(isOn: Binding(
                        get: { selected.contains(p) },
                        set: { on in if on { selected.insert(p) } else { selected.remove(p) } }
                    )) {
                        Label(p.isAvailable ? p.displayName : "\(p.displayName) (yakında)", systemImage: p.symbolName)
                    }
                    .disabled(!p.isAvailable)
                }
            }

            SwiftUI.Section("Kontrol") {
                if issues.isEmpty {
                    Label("Sorun yok", systemImage: "checkmark.circle").foregroundStyle(.green)
                } else {
                    ForEach(issues) { issue in
                        Label("\(issue.platform.displayName): \(issue.message)",
                              systemImage: issue.severity == .error ? "xmark.octagon" : "exclamationmark.triangle")
                            .foregroundStyle(issue.severity == .error ? .red : .orange)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Yeni gönderi")
    }

    private func suggest() async {
        isWorking = true
        defer { isWorking = false }
        aiMessage = nil
        let platform = Platform.allCases.first(where: selected.contains) ?? .instagram
        do {
            suggestions = try await ai.suggestCaptions(brief: brief, platform: platform, count: 3)
        } catch {
            suggestions = []
            aiMessage = error.localizedDescription
        }
    }
}
