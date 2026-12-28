# SocialWorks

Sosyal medya yöneticilerinin müşterilerini tek yerden yönettiği macOS, iOS ve iPadOS uygulaması. Her müşterinin
ayrı bir sayfası vardır; hesapları, içerikleri ve planı o sayfaya aittir. App Store'da aylık abonelikle satılacak.

Plan: [SocialWorks – Mimari ve Yol Haritası Planı](https://claude.ai/artifact/4J7oJunumJpyX7E1XvwA4D)

## Durum (v1.0, yayın öncesi)

- Gönderi hazırlama: görsel ve video ekleme, hesap başına ayrı metin, gönderi/hikâye/Reels, YouTube başlığı ve gizliliği
- **Şimdi paylaş** ve **Zamanla**: yayını sunucu yapar, uygulama kapalı olsa da sürer; sonuç hesap hesap görünür, başarısız olan yeniden denenir
- Müşteri sayfaları, ortak takvim, genel bakış, üç tema (Gün batımı, Gece, Dalgalar)
- Apple ile giriş, hesap bağlama, hesap silme, uygulama içi gizlilik politikası (`docs/gizlilik.md`)
- StoreKit 2 abonelikleri; kimin abone olduğuna sunucu, Apple'ın imzasını doğrulayarak karar verir
- `Packages/SocialKit`:
  - `SWCore`: platformlar, içerik kuralları, yayın öncesi kontrol, SwiftData modelleri, sunucuyla eşitleme
  - `SWAI`: `AIProvider` protokolü, Apple Intelligence (Foundation Models) sağlayıcısı
  - `SWConnectors`: sunucu istemcisi (giriş, müşteri sayfaları, hesap bağlama, yayın, abonelik)
  - `SWPublishing`: medyanın platformlara göre hazırlanması ve saklanması
- `supabase/`: veritabanı, yayın kuyruğu, abonelik ve hesap fonksiyonları (`supabase/README.md`)

### Mağazadan önce kalanlar

- Platform uygulamaları ve sunucu ayarları: `supabase/README.md` > Kurulum
- App Store Connect'te dört abonelik ürünü (`SubscriptionStore.productIDs`); `Config/SocialWorks.storekit` fiyatları örnektir
- Meta uygulama incelemesi ve Google OAuth doğrulaması (bunlar bitene kadar yalnızca kendi/test hesapların bağlanır)
- `docs/gizlilik.md` metninin herkese açık bir web adresinde yayınlanması
- İngilizce arayüz (String Catalog)

MVP platformları: Instagram, Facebook, Threads, YouTube. LinkedIn ve TikTok faz 2, X faz 3.

## Geliştirme

Gerekenler: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate
open SocialWorks.xcodeproj
```

Takım kimliğini `Config/Signing.local.xcconfig` dosyasına yaz (git'e girmez):

```
DEVELOPMENT_TEAM = ABCDE12345
```

Testler:

```bash
swift test --package-path Packages/SocialKit
xcodebuild -project SocialWorks.xcodeproj -scheme SocialWorks -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGN_ENTITLEMENTS=SocialWorks/Entitlements/macOS-unsigned.entitlements test
```

Sunucu testleri: `supabase/README.md` > Testler. Simge `swift scripts/icon.swift` ile yeniden çizilir.

İmzasız Mac derlemesinde Apple ile giriş çalışmaz; bunun için takım kimliği gerekir.

Örnek müşterilerle denemek için uygulamayı `-demoData` argümanıyla başlat (yalnızca Debug; veri diske yazılmaz).
Bir temayı doğrudan açmak için `-appTheme sunset|night|waves` ekle.

## İlkeler

- Her hesap ve gönderi bir müşteriye aittir; başka müşterinin hesabına paylaşım hem uygulamada hem veritabanında reddedilir.
- Platform erişim anahtarları cihaza gelmez; yayın her zaman sunucudan yapılır.
- Kullanıcının kendi yapay zeka anahtarı (BYOK) yalnızca cihazın anahtar zincirinde durur.
- Mağaza görsellerinde ve uygulamada platform logoları kullanılmaz (App Store 5.2); SF Symbols kullanılır.
- Platform kuralları (`PlatformRules.swift`) 28 Aralık 2026'da resmi belgelerle karşılaştırıldı.
