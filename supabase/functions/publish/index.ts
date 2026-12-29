// Yayın kuyruğu. verify_jwt kapalı dağıtılır; her yol çağıranı burada kendisi doğrular.
//   POST /publish/enqueue   kullanıcı     { client_id, local_post_id, kind, title, privacy, made_for_kids, scheduled_at?, media, targets }
//   POST /publish/cancel    kullanıcı     { local_post_id }   yayını başlamamış gönderiyi kuyruktan çıkarır
//   POST /publish/forget    kullanıcı     { local_post_id }   sonuçlanmış gönderinin kaydını siler
//   POST /publish/retry     kullanıcı     { local_post_id }   başarısız hedefleri yeniden dener
//   POST /publish/run       zamanlayıcı   kuyruğu çalıştırır
//   POST /publish/maintain  zamanlayıcı   anahtar yenileme, dosya temizliği
import { createClient } from "npm:@supabase/supabase-js@2";
import { type Deps, maintain, runQueue } from "./worker.ts";

declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const secretKeys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
const admin = createClient(Deno.env.get("SUPABASE_URL")!, secretKeys.default ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } });

/** Ücretsiz planda işçi 150 saniyede durdurulur; bütçe bunun altında kalır. */
const BUDGET_MS = 110_000;

class Rejected extends Error {}
const known = new Set(["client_not_found", "account_not_found", "subscription_required", "no_targets", "media_missing",
  "already_publishing", "post_not_found"]);

async function rpc(name: string, args: Record<string, unknown>) {
  const { data, error } = await admin.rpc(name, args);
  if (error) {
    if (known.has(error.message)) throw new Rejected(error.message);
    // 22P02 ve benzerleri: istemciden gelen değer biçimi hatalı.
    if (/^22|^23/.test(error.code ?? "")) throw new Rejected("invalid_request");
    console.error("rpc", name, error.code, error.message);
    throw new Error("database_error");
  }
  return data;
}

const deps: Deps = {
  rpc,
  fetch,
  env: (name) => Deno.env.get(name),
  sign: async (paths) => {
    const { data, error } = await admin.storage.from("media").createSignedUrls(paths, 6 * 3600);
    if (error) throw new Error("sign_failed");
    return data.map((d) => {
      if (!d.signedUrl) throw new Error("sign_failed");
      return d.signedUrl;
    });
  },
};

const removeMedia = async (paths: string[]) => {
  const { error } = await admin.storage.from("media").remove(paths);
  if (error) console.error("media remove", error.message);
};

const json = (body: unknown, status = 200) => Response.json(body, { status });
const runInBackground = () => EdgeRuntime.waitUntil(runQueue(deps, BUDGET_MS).catch((e) => console.error("queue", e.message)));

async function userID(req: Request): Promise<string | null> {
  const token = req.headers.get("Authorization")?.replace(/^Bearer /, "");
  if (!token) return null;
  const { data } = await admin.auth.getUser(token);
  return data.user?.id ?? null;
}

async function forCron(route: string, req: Request) {
  const secret = req.headers.get("x-cron-secret");
  if (!secret || !(await rpc("is_cron_secret", { p_secret: secret }))) return json({ error: "not_authenticated" }, 401);
  if (route === "run") runInBackground();
  else EdgeRuntime.waitUntil(maintain(deps, removeMedia).then((r) => console.log("maintain", r), (e) => console.error("maintain", e.message)));
  return json({ ok: true }, 202);
}

async function forUser(route: string, user: string, body: any) {
  const post = { p_user: user, p_local_post: body.local_post_id };
  switch (route) {
    case "enqueue":
      await rpc("enqueue_post", {
        ...post, p_client: body.client_id, p_kind: body.kind ?? "feed", p_title: body.title ?? "",
        p_privacy: body.privacy ?? "public", p_made_for_kids: body.made_for_kids ?? false,
        p_scheduled_at: body.scheduled_at ?? null, p_media: body.media ?? [], p_targets: body.targets ?? [],
      });
      if (!body.scheduled_at) runInBackground();
      break;
    case "retry":
      await rpc("retry_post", post);
      runInBackground();
      break;
    default:
      await rpc(route === "cancel" ? "cancel_post" : "forget_post", post);
  }
  return json({ ok: true });
}

Deno.serve(async (req) => {
  const route = new URL(req.url).pathname.split("/").pop() ?? "";
  if (req.method !== "POST") return json({ error: "not_found" }, 404);
  try {
    if (["run", "maintain"].includes(route)) return await forCron(route, req);
    if (!["enqueue", "cancel", "forget", "retry"].includes(route)) return json({ error: "not_found" }, 404);
    const user = await userID(req);
    if (!user) return json({ error: "not_authenticated" }, 401);
    return await forUser(route, user, await req.json().catch(() => ({})));
  } catch (error) {
    if (error instanceof Rejected) return json({ error: error.message }, 400);
    console.error((error as Error).message);
    return json({ error: "server_error" }, 500);
  }
});
