# Sunucu (Supabase)

Durum: proje açık (`naoxzuxiifrnhfaerldr`, eu-central-1). Şema ve dört fonksiyon (`oauth`, `publish`,
`appstore`, `account`) yüklü. Uygulanmış migration dosyaları değiştirilmez; her şema değişikliği yeni bir migration'dır.

## Kurulum (bir kez, elle)

1. Authentication > Providers > Apple: açık, client ID `com.ilkerozdemir.socialworks`
2. Meta ve Google geliştirici uygulamalarında yönlendirme adresi:
   `https://naoxzuxiifrnhfaerldr.supabase.co/functions/v1/oauth/callback`
3. Edge Functions > Secrets: `INSTAGRAM_APP_ID`, `INSTAGRAM_APP_SECRET`, `FACEBOOK_APP_ID`, `FACEBOOK_APP_SECRET`,
   `THREADS_APP_ID`, `THREADS_APP_SECRET`, `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`
4. Hesap silinince Apple oturum iznini de kaldırmak için (isteğe bağlı): `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`
5. App Store Connect > App Store Server Notifications (sürüm 2, Production ve Sandbox):
   `https://naoxzuxiifrnhfaerldr.supabase.co/functions/v1/appstore/notifications`

Vault'taki `project_url` ve `cron_secret` eklendi; `project_url` silinirse zamanlayıcı durur. Tüm fonksiyonlar `verify_jwt`
kapalı yüklenir, çünkü çağıranı kendileri doğrular.

Uygulama sahibinin aboneliği satın almadan elle verilir (`internal.owner`; mağaza bildirimi bunu ezmez):

```sql
insert into public.subscriptions (user_id, product_id, original_transaction_id, status)
values ('<kullanıcı kimliği>', 'internal.owner', 'internal-owner', 'active');
```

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

## Yayın

`functions/publish` hem anında hem zamanlanmış paylaşımı yapar:

1. Uygulama medyayı `media` deposuna yükler, `/enqueue` ile kuyruğa alır. Tarih yoksa yayın hemen başlar.
2. `pg_cron` her dakika zamanı gelen hedef varsa `/run` çağırır; `claim_publish_targets` hedefleri kilitler.
3. `publishers.ts` platformla konuşur ve her ara adımı kaydeder; yarıda kesilen iş kaldığı yerden sürer.
4. Her saat `/maintain` süresi yaklaşan anahtarları yeniler ve gerekmeyen dosyaları siler.

Yayın isteği gittikten sonra yanıt kaybolursa gönderi yeniden gönderilmez, `result_unknown` yazılır: iki kez paylaşmaktansa
kullanıcıya sorulur. Hata kodlarının Türkçesi `PublishProblem.swift` içindedir. 24 saatten fazla gecikmiş gönderi yayınlanmaz.

Dosya sınırı Supabase'in ücretsiz planında 50 MB'tır (`MediaStore.swift` içindeki sınır da odur).

## Abonelik ve hesap silme

- `functions/appstore`: `/verify` satın almayı, `/notifications` yenileme, iptal ve iadeyi işler. Apple'ın imzası Apple Root CA G3'e
  kadar doğrulanır; abonelik `appAccountToken` ile tek bir SocialWorks hesabına bağlanır.
- `functions/account`: `/delete` kullanıcının dosyalarını, verilerini ve hesabını siler.

## Testler

PGlite ve Deno proje dışında bir klasöre kurulur (`npm i @electric-sql/pglite deno`).

```bash
node --test supabase/tests/providers.test.mjs supabase/tests/publishers.test.mjs
PGLITE=<yol>/@electric-sql/pglite/dist/index.js node supabase/tests/clients.mjs
PGLITE=<yol>/@electric-sql/pglite/dist/index.js node supabase/tests/publishing.mjs
deno test --allow-env --allow-read --no-lock --node-modules-dir=none supabase/tests/appstore.test.ts
```

Platform client secret'ları yalnızca Supabase secrets içinde durur, uygulamaya gömülmez.
