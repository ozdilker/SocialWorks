# Sunucu (Supabase)

Durum: proje açık (`naoxzuxiifrnhfaerldr`, eu-central-1). Şema ve `oauth` fonksiyonu yüklü. Uygulanmış migration
dosyaları değiştirilmez; her şema değişikliği yeni bir migration'dır.

## Kurulum (bir kez, elle)

1. Authentication > Providers > Apple: açık, client ID `com.ilkerozdemir.socialworks`
2. Meta ve Google geliştirici uygulamalarında yönlendirme adresi:
   `https://naoxzuxiifrnhfaerldr.supabase.co/functions/v1/oauth/callback`
3. Edge Functions > Secrets: `INSTAGRAM_APP_ID`, `INSTAGRAM_APP_SECRET`, `FACEBOOK_APP_ID`, `FACEBOOK_APP_SECRET`,
   `THREADS_APP_ID`, `THREADS_APP_SECRET`, `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`

`create_client` etkin bir `subscriptions` satırı ister. StoreKit ürünleri açılana kadar bu satır elle eklenir.

## Hesap bağlama

`functions/oauth` tek fonksiyondur ve `verify_jwt` kapalı yüklenir, çünkü `/callback` adresini platformlar çağırır;
`/start` ve `/choose` kullanıcıyı kendileri doğrular. `state` tek kullanımlıktır, anahtarlar Vault'a yazılır.
Birden çok Facebook Sayfası varsa kullanıcı uygulamada seçer. Testler: `node --test supabase/tests/providers.test.mjs`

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
| `enqueue-post` | Uygulamadan gelen gönderiyi (`client_id`, `local_post_id`) kuyruğa alır (abonelik kontrolüyle) |
| `publish-due` | pg_cron ile dakikada bir: zamanı gelen hedefleri yayınlar, hata olursa yeniden dener |
| `refresh-tokens` | Süresi yaklaşan anahtarları yeniler |
| `appstore-notifications` | App Store Server Notifications v2'yi doğrulayıp `subscriptions` tablosunu günceller |

Platform client secret'ları yalnızca Supabase secrets içinde durur, uygulamaya gömülmez.
