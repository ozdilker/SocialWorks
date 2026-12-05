# Sunucu (Supabase)

Durum: şema taslağı hazır, proje henüz açılmadı.

Planlanan Edge Functions:

| Fonksiyon | Görev |
| --- | --- |
| `oauth-start` | Platformun yetkilendirme adresini tek kullanımlık `state` ile üretir |
| `oauth-callback` | Kodu anahtara çevirir, Vault'a yazar, `socialworks://connected` adresine döner |
| `enqueue-post` | Uygulamadan gelen gönderiyi kuyruğa alır (abonelik kontrolüyle) |
| `publish-due` | pg_cron ile dakikada bir: zamanı gelen hedefleri yayınlar, hata olursa yeniden dener |
| `refresh-tokens` | Süresi yaklaşan anahtarları yeniler |
| `appstore-notifications` | App Store Server Notifications v2'yi doğrulayıp `subscriptions` tablosunu günceller |

Platform client secret'ları yalnızca Supabase secrets içinde durur, uygulamaya gömülmez.
