import SwiftUI
import SwiftData
import SWCore

/// Bağlı hesaplar. Bağlama akışı sunucu (OAuth) hazır olunca etkinleşecek.
struct AccountsView: View {
    @Query(sort: \SocialAccount.connectedAt) private var accounts: [SocialAccount]

    var body: some View {
        List {
            SwiftUI.Section("Bağlı hesaplar") {
                if accounts.isEmpty {
                    Text("Henüz hesap bağlanmadı.").foregroundStyle(.secondary)
                }
                ForEach(accounts) { a in
                    Label("\(a.platform.displayName) · @\(a.handle)", systemImage: a.platform.symbolName)
                }
            }
            SwiftUI.Section("Hesap bağla") {
                ForEach(Platform.allCases) { p in
                    HStack {
                        Label(p.displayName, systemImage: p.symbolName)
                        Spacer()
                        Button(p.isAvailable ? "Bağla" : "Yakında") {}
                            .disabled(true)
                    }
                }
            }
        }
        .navigationTitle("Hesaplar")
    }
}
