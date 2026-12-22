# SocialWorks

Sosyal medya yöneticilerinin müşterilerini tek yerden yönettiği macOS, iOS ve iPadOS uygulaması. Her müşterinin
ayrı bir sayfası vardır; hesapları, içerikleri ve planı o sayfaya aittir. App Store'da aylık abonelikle satılacak.

Plan: [SocialWorks – Mimari ve Yol Haritası Planı](https://claude.ai/artifact/4J7oJunumJpyX7E1XvwA4D)

## Durum (v0.1, iskelet)

- SwiftUI multiplatform uygulama: genel bakış, müşteri sayfaları (içerikler, plan, hesaplar), ortak takvim, gönderi taslağı, Ayarlar
- Üç tema (Gün batımı, Gece, Dalgalar); Ayarlar'dan seçilir. Renkler `SocialWorks/Design/AppTheme.swift` içinde, manzaralar kodla çizilir
- Apple ile giriş ve hesap bağlama (sunucu kurulumu: `supabase/README.md`)
- `Packages/SocialKit`:
  - `SWCore`: platformlar, içerik kuralları, yayın öncesi kontrol, SwiftData modelleri (testli)
  - `SWAI`: `AIProvider` protokolü, Apple Intelligence (Foundation Models) sağlayıcısı
  - `SWConnectors`: sunucu istemcisi (giriş, müşteri sayfaları, hesap bağlama, kuyruğa alma)
- StoreKit 2 abonelik durumu ve Apple'ın hazır abonelik ekranı (ürünler App Store Connect'te henüz yok)
- `supabase/`: veritabanı şeması, hesap bağlama fonksiyonu ve planlanan diğer fonksiyonlar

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
node --test supabase/tests/providers.test.mjs
```

İmzasız Mac derlemesinde Apple ile giriş çalışmaz; bunun için takım kimliği gerekir.

Örnek müşterilerle denemek için uygulamayı `-demoData` argümanıyla başlat (yalnızca Debug; veri diske yazılmaz).
Bir temayı doğrudan açmak için `-appTheme sunset|night|waves` ekle.

Veritabanı şemasının testleri: `node supabase/tests/clients.mjs` (kurulum dosyanın başında).

## İlkeler

- Her hesap ve gönderi bir müşteriye aittir; başka müşterinin hesabına paylaşım hem uygulamada hem veritabanında reddedilir.
- Platform erişim anahtarları cihaza gelmez; yayın her zaman sunucudan yapılır.
- Kullanıcının kendi yapay zeka anahtarı (BYOK) yalnızca cihazın anahtar zincirinde durur.
- Mağaza görsellerinde ve uygulamada platform logoları kullanılmaz (App Store 5.2); SF Symbols kullanılır.
- Platform kuralları (`PlatformRules.swift`) Haziran 2026 bilgisine dayanır; yayın öncesi güncel belgelerle doğrulanmalı.
