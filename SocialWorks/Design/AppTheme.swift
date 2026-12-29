import Observation
import SwiftUI

/// Kullanıcının Ayarlar'dan seçtiği görünüm.
enum AppTheme: String, CaseIterable, Identifiable {
    case sunset, night, waves

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sunset: "Gün batımı"
        case .night: "Gece"
        case .waves: "Dalgalar"
        }
    }

    var palette: Palette {
        switch self {
        case .sunset: .sunset
        case .night: .night
        case .waves: .waves
        }
    }
}

/// Seçili tema; cihazda saklanır. Renkler `Paper` üzerinden okunduğu için değişince tüm ekranlar yenilenir.
@MainActor @Observable
final class ThemeStore {
    static let shared = ThemeStore()
    private static let key = "appTheme"

    var theme: AppTheme { didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.key) } }

    private init() {
        theme = UserDefaults.standard.string(forKey: Self.key).flatMap(AppTheme.init) ?? .sunset
    }
}

/// Sayı kartının zemini, dalgaları ve yazısı.
struct StatStyle {
    let background: Color
    let wave: Color
    let ink: Color
}

struct Palette {
    let colorScheme: ColorScheme
    /// Başlıklar ve simgeler.
    let heading: Color
    let ink: Color
    let inkSoft: Color
    let card: Color
    let cardEdge: Color
    let shadow: Color
    /// Yan menü, alt menü ve sekmeler.
    let bar: Color
    let barDeep: Color
    let barEdge: Color
    let onBar: Color
    let selection: Color
    let onSelection: Color
    let line: Color
    let button: Color
    let onButton: Color
    let accent: Color
    /// Grafik serileri.
    let chart: [Color]
    let track: Color
    let stats: [StatStyle]
    let thumbnailSky: [Color]
    /// Yan menü kenara bitişik mi, yoksa manzaranın üstünde ayrı bir levha mı?
    let floatingSidebar: Bool
    let ornament: String

    static let sunset: Palette = {
        let cream = Color(hex: 0xFBF4E9), ink = Color(hex: 0x1F3A44)
        func stat(_ wave: UInt32) -> StatStyle { StatStyle(background: cream, wave: Color(hex: wave), ink: ink) }
        return Palette(
            colorScheme: .light, heading: Color(hex: 0x1E4E5B), ink: ink, inkSoft: Color(hex: 0x5C6E73),
            card: cream, cardEdge: .white.opacity(0.7), shadow: Color(hex: 0x163F4C).opacity(0.22),
            bar: Color(hex: 0x1E4E5B), barDeep: Color(hex: 0x163F4C), barEdge: .clear, onBar: cream,
            selection: Color(hex: 0xF6D48F), onSelection: Color(hex: 0x163F4C), line: Color(hex: 0xD9A441),
            button: Color(hex: 0x1E4E5B), onButton: cream, accent: Color(hex: 0x2B7F80),
            chart: [Color(hex: 0x2B7F80), Color(hex: 0xE9894F), Color(hex: 0xD8C9A3)], track: Color(hex: 0xD8C9A3).opacity(0.4),
            stats: [stat(0x9A7DB6), stat(0xEE8F55), stat(0x6D9A6A), stat(0x4F8FB0)],
            thumbnailSky: [Color(hex: 0xF9CFA0), cream], floatingSidebar: false, ornament: "leaf")
    }()

    static let night: Palette = {
        let cream = Color(hex: 0xFBEBD8), navy = Color(hex: 0x0E1A35), peach = Color(hex: 0xF7D0B6)
        return Palette(
            colorScheme: .dark, heading: cream, ink: Color(hex: 0xF6EEE6), inkSoft: Color(hex: 0xB4BFD6),
            card: Color(hex: 0x111D3A), cardEdge: Color(hex: 0xF7D0B6).opacity(0.28), shadow: .black.opacity(0.45),
            bar: Color(hex: 0x14213F), barDeep: Color(hex: 0x0B1429), barEdge: Color(hex: 0xF7D0B6).opacity(0.35), onBar: cream,
            selection: peach, onSelection: navy, line: Color(hex: 0xF0C79A),
            button: peach, onButton: navy, accent: Color(hex: 0xA9CBF2),
            chart: [Color(hex: 0xA9CBF2), Color(hex: 0xE0717F), Color(hex: 0xFBE3C4)], track: .white.opacity(0.12),
            stats: [StatStyle(background: Color(hex: 0xFBE9D2), wave: Color(hex: 0x2C4674), ink: navy),
                    StatStyle(background: Color(hex: 0xBAD6F7), wave: Color(hex: 0x2566A8), ink: navy),
                    StatStyle(background: Color(hex: 0xF6BDC0), wave: Color(hex: 0xA5304A), ink: navy),
                    StatStyle(background: Color(hex: 0xFBE9D2), wave: Color(hex: 0x2C4674), ink: navy)],
            thumbnailSky: [Color(hex: 0x1D315C), Color(hex: 0x5A6F9C)], floatingSidebar: true, ornament: "moon.stars")
    }()

    static let waves: Palette = {
        let cream = Color(hex: 0xF9F1E7), ink = Color(hex: 0x12283A), petrol = Color(hex: 0x0D4152)
        func stat(_ wave: UInt32) -> StatStyle { StatStyle(background: cream, wave: Color(hex: wave), ink: ink) }
        return Palette(
            colorScheme: .light, heading: Color(hex: 0x12304A), ink: ink, inkSoft: Color(hex: 0x54656F),
            card: cream, cardEdge: .white.opacity(0.8), shadow: Color(hex: 0x0B3442).opacity(0.28),
            bar: petrol, barDeep: Color(hex: 0x0A3444), barEdge: Color(hex: 0x7FB4BC).opacity(0.5), onBar: cream,
            selection: Color(hex: 0xF6E5CC), onSelection: Color(hex: 0x0A3444), line: Color(hex: 0xC9342F),
            button: petrol, onButton: cream, accent: Color(hex: 0x17707F),
            chart: [petrol, Color(hex: 0xD2433B), Color(hex: 0xE6C08C)], track: Color(hex: 0xD9D2C8),
            stats: [stat(0x2F7F92), stat(0x14586C), stat(0xC9342F), stat(0x2F7F92)],
            thumbnailSky: [Color(hex: 0xA9CDD0), cream], floatingSidebar: true, ornament: "water.waves")
    }()
}
