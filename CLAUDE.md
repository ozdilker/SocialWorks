# SocialWorks: geliştirme notları

- Kullanıcı Türkçe yazar; arayüz metinleri şimdilik Türkçe, yayın öncesi String Catalog ile İngilizce eklenecek.
- Proje XcodeGen ile üretilir: `project.yml` değiştir, `.xcodeproj` dosyasını elle düzenleme (git'e girmez).
- Swift 5 dil kipi, dağıtım hedefi iOS/macOS 26 (Foundation Models için).
- İş mantığı `Packages/SocialKit` içinde ve `swift test` ile test edilir; uygulama hedefi yalnızca arayüz.
- Yeni platform: `Platform` + `PlatformRules` + sunucuda yayıncı; uygulamada `isAvailable` fazla açılır.
- Benzer yapı: kullanıcının kendi projesi "Hikayeci Hermes" (~/Hikayeci Hermes). Kod sahibi kullanıcı; yeniden kullanım izni var.
  O klasör salt okunur: değiştirme. Aktarılan kısımlar: SWPublishing (Instagram/Facebook yayıncıları, medya), SWMedia (Reels).
