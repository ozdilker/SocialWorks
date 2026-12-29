// Hesap silme (App Store 5.1.1(v)). verify_jwt kapalı dağıtılır; kullanıcıyı burada doğrular.
//   POST /account/delete  { authorization_code? }
// Dosyalar, Apple oturum izni ve kullanıcı silinir; müşteri sayfaları, gönderiler ve platform anahtarları
// kullanıcıyla birlikte veritabanında zincirleme silinir. Platformlardaki paylaşımlara dokunulmaz.
import { createClient } from "npm:@supabase/supabase-js@2";
import { revokeApple } from "./apple.ts";

const secretKeys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
const admin = createClient(Deno.env.get("SUPABASE_URL")!, secretKeys.default ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } });

const json = (body: unknown, status = 200) => Response.json(body, { status });

async function deleteMedia(user: string) {
  while (true) {
    const { data, error } = await admin.rpc("user_media", { p_user: user, p_limit: 500 });
    if (error) throw new Error(error.message);
    if (!data.length) return;
    const removed = await admin.storage.from("media").remove(data);
    // Hiçbir dosya silinemediyse döngü bitmezdi.
    if (removed.error || !removed.data.length) throw new Error(removed.error?.message ?? "media_not_removed");
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST" || !new URL(req.url).pathname.endsWith("/delete")) return json({ error: "not_found" }, 404);
  try {
    const token = req.headers.get("Authorization")?.replace(/^Bearer /, "") ?? "";
    const user = token ? (await admin.auth.getUser(token)).data.user?.id : null;
    if (!user) return json({ error: "not_authenticated" }, 401);
    const { authorization_code } = await req.json().catch(() => ({}));

    await deleteMedia(user);
    if (authorization_code) {
      // Apple tarafındaki izin kaldırılamazsa hesap yine silinir; kullanıcı izni Apple hesabından da kaldırabilir.
      await revokeApple(authorization_code, (name) => Deno.env.get(name)).catch((e) => console.error("apple revoke", e.message));
    }
    const { error } = await admin.auth.admin.deleteUser(user);
    if (error) throw new Error(error.message);
    return json({ ok: true });
  } catch (error) {
    console.error("delete", (error as Error).message);
    return json({ error: "server_error" }, 500);
  }
});
