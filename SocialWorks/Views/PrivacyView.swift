import SwiftUI

/// Gizlilik politikası. Aynı metin docs/gizlilik.md dosyasında durur; App Store Connect için web adresinde de yayınlanmalı.
struct PrivacyView: View {
    private static let sections: [(String, String)] = [
        ("Topladığımız bilgiler", "Apple ile girişte Apple'ın verdiği kullanıcı kimliği ve e-posta adresi (gizlemeyi seçersen Apple'ın aktarma adresi), müşteri sayfalarının adları, bağladığın sosyal hesapların adları ve erişim anahtarları, paylaşıma gönderdiğin metin, görsel ve videolar, abonelik durumun."),
        ("Ne için kullanıyoruz", "Yalnızca gönderilerini seçtiğin hesaplarda, seçtiğin zamanda paylaşmak ve aboneliğini doğrulamak için. Reklam ya da takip için kullanmayız, satmayız."),
        ("Nerede saklanır", "Veriler Avrupa Birliği'ndeki (Frankfurt) Supabase sunucularında durur. Sosyal hesap erişim anahtarları şifreli saklanır ve cihazına hiç gönderilmez. Taslakların ve dosyaları yalnızca cihazındadır; paylaşıma ya da zamanlamaya gönderince sunucuya yüklenir."),
        ("Kimlerle paylaşılır", "Gönderi içeriği, seçtiğin platforma (Instagram, Facebook, Threads, YouTube) iletilir. YouTube bağlantısı YouTube API Hizmetleri'ni kullanır; YouTube Hizmet Şartları ve Google Gizlilik Politikası (policies.google.com/privacy) geçerlidir. Google iznini myaccount.google.com/permissions adresinden kaldırabilirsin."),
        ("Ne kadar saklanır", "Yüklenen dosyalar paylaşımdan yaklaşık bir gün sonra, paylaşılamayan gönderilerinki bir hafta sonra silinir. Bir hesabı kaldırınca erişim anahtarı hemen silinir."),
        ("Yapay zeka", "Metin önerileri Apple Intelligence ile cihazında hazırlanır; bize gönderilmez."),
        ("Verilerini silme", "Ayarlar > Hesabı sil ile sunucudaki tüm verilerini kalıcı olarak silebilirsin."),
        ("İletişim", "Sorular ve talepler için App Store sayfasındaki destek adresinden bize ulaşabilirsin."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Gizlilik politikası").font(Paper.title(32)).foregroundStyle(Paper.heading)
                Text("Son güncelleme: 28 Aralık 2026").font(.footnote).foregroundStyle(Paper.inkSoft)
                ForEach(Self.sections, id: \.0) { title, text in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                        Text(text)
                    }
                }
            }
            .foregroundStyle(Paper.ink)
            .textSelection(.enabled)
            .padding(24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.card)
    }
}

struct PrivacySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PrivacyView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 560, height: 620)
        #endif
    }
}
