import SwiftUI
import SWCore

/// Seçili temanın renkleri, yazı biçimleri ve ortak parçalar.
@MainActor @dynamicMemberLookup
enum Paper {
    static var palette: Palette { ThemeStore.shared.theme.palette }
    static subscript<T>(dynamicMember path: KeyPath<Palette, T>) -> T { palette[keyPath: path] }

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .serif) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension ClientColor {
    var color: Color {
        switch self {
        case .blue: Color(hex: 0x4F8FB0)
        case .purple: Color(hex: 0x9A7DB6)
        case .pink: Color(hex: 0xDB8A9C)
        case .red: Color(hex: 0xC75C52)
        case .orange: Color(hex: 0xEE8F55)
        case .yellow: Color(hex: 0xE3B548)
        case .green: Color(hex: 0x6D9A6A)
        case .teal: Color(hex: 0x2B7F80)
        }
    }
}

extension Locale {
    /// Arayüz metinleri şimdilik yalnızca Türkçe; tarihler de aynı dilde görünsün.
    static let turkish = Locale(identifier: "tr_TR")
}

extension View {
    func paperCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // Gölge yalnızca kağıtta; metnin arkasına düşmez.
                RoundedRectangle(cornerRadius: 16).fill(Paper.card).stroke(Paper.cardEdge)
                    .shadow(color: Paper.shadow, radius: 8, y: 4)
            }
    }

    /// Form ekranları için kağıt zemin.
    func paperForm() -> some View {
        self.formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background {
                PaperLandscape(calm: true)
                    #if os(macOS)
                    // macOS formda satır zeminini uygulamaz; yazılar okunsun diye manzara geri çekilir.
                    .overlay(Paper.card.opacity(0.82))
                    #endif
                    .ignoresSafeArea()
            }
            .foregroundStyle(Paper.ink)
            .tint(Paper.accent)
            .toolbarTitleDisplayMode(.inline)
    }
}

/// Başlıklı kart.
struct PaperPanel<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(Paper.ink)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .paperCard()
    }
}

/// Altında renkli kağıt dalgalar olan sayı kartı. `slot`: temadaki kart renginin sırası.
struct StatCard: View {
    let title: String
    let value: Int
    let symbol: String
    var slot = 0
    /// Müşteri sayfasında dalgalar müşterinin renginde olur.
    var tint: Color?

    var body: some View {
        let style = Paper.stats[slot % Paper.stats.count]
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).font(.title2)
            Text(title).font(.subheadline)
            Text(value, format: .number).font(.title.bold())
        }
        .foregroundStyle(style.ink)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 152, alignment: .topLeading)
        .background {
            ZStack {
                style.background
                ForEach(0..<3) { i in
                    Hills(level: 0.78 + Double(i) * 0.07, height: 0.07, waves: 1.3 + Double(i) * 0.4, phase: Double(i) * 1.9 + 0.6)
                        .fill((tint ?? style.wave).opacity(0.32 + Double(i) * 0.26))
                        .shadow(color: .black.opacity(0.10), radius: 2, y: -1)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 16))
        .shadow(color: Paper.shadow, radius: 8, y: 4)
        .accessibilityElement(children: .combine)
    }
}

/// Tüm sayfaların ortak yapısı: serif başlık, altın çizgili alt başlık, kartlar.
struct PaperPage<Actions: View, Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content
    @Environment(\.isCompact) private var isCompact

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(Paper.title(isCompact ? 36 : 46)).foregroundStyle(Paper.heading)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 10) {
                        Rectangle().fill(Paper.line).frame(width: 24, height: 1)
                        Text(subtitle).font(.subheadline).foregroundStyle(Paper.ink)
                        Rectangle().fill(Paper.line).frame(width: 48, height: 1)
                    }
                    HStack(spacing: 10) { actions }.buttonStyle(PaperButtonStyle())
                }
                .padding(.top, isCompact ? 72 : 96)
                content
            }
            .padding(.horizontal, isCompact ? 16 : 24)
            .padding(.bottom, isCompact ? 32 : 120)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }
}

struct PaperButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(prominent ? Paper.onButton : Paper.ink)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 11).fill(prominent ? Paper.button : Paper.card).stroke(prominent ? .clear : Paper.cardEdge)
                    .shadow(color: Paper.shadow, radius: 4, y: 2)
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
            .contentShape(Rectangle())
    }
}

extension EnvironmentValues {
    /// iPhone genişliği: yan menü yerine alt menü kullanılır.
    @Entry var isCompact = false
}
