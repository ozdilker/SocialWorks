# Sunucu (Supabase)

Durum: şema taslağı hazır, proje henüz açılmadı.

## Müşteri sayfaları

Hesaplar, gönderiler ve hedefler zorunlu `client_id` taşır. Bileşik yabancı anahtarlar, bir gönderinin
başka müşterinin hesabına hedeflenmesini veritabanı düzeyinde reddeder.

- `create_client(client_name, client_color)`: sayfa açar, paketin müşteri sınırını denetler
- `set_client_archived(target, archived)`: arşivler ya da geri alır; geri alma da sınıra tabidir
- Hesap, sayfa ya da kullanıcı silinince `account_tokens` tetikleyicisi Vault'taki anahtarları da siler
- `plan_limits` içindeki 3 ve 15 sayıları örnektir

Şemanın kural testleri: `node supabase/tests/clients.mjs` (PGlite gerekir, dosyanın başına bak).

Planlanan Edge Functions:

| Fonksiyon | Görev |
| --- | --- |
| `oauth-start` | Seçilen müşteri (`client_id`) için platformun yetkilendirme adresini tek kullanımlık `state` ile üretir |
| `oauth-callback` | Kodu anahtara çevirir, Vault'a yazar, `socialworks://connected` adresine döner |
| `enqueue-post` | Uygulamadan gelen gönderiyi (`client_id`, `local_post_id`) kuyruğa alır (abonelik kontrolüyle) |
| `publish-due` | pg_cron ile dakikada bir: zamanı gelen hedefleri yayınlar, hata olursa yeniden dener |
| `refresh-tokens` | Süresi yaklaşan anahtarları yeniler |
| `appstore-notifications` | App Store Server Notifications v2'yi doğrulayıp `subscriptions` tablosunu günceller |

Platform client secret'ları yalnızca Supabase secrets içinde durur, uygulamaya gömülmez.
