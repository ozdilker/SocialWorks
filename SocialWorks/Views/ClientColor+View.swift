import SwiftUI
import SWCore

extension ClientColor {
    var color: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        }
    }
}

/// Müşteri adı ve rengi. Yanlış müşteriden paylaşımı önlemek için müşterinin geçtiği her ekranda aynı görünür.
struct ClientLabel: View {
    let client: Client

    var body: some View {
        Label {
            Text(client.name)
        } icon: {
            Image(systemName: "circle.fill").foregroundStyle(client.color.color)
        }
    }
}
