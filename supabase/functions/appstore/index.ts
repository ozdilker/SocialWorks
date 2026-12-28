// App Store abonelikleri. verify_jwt kapalı dağıtılır: bildirimleri Apple çağırır, kimlik Apple'ın imzasıdır.
//   POST /appstore/verify         kullanıcı  { transactions: [JWS] }  satın almanın hemen ardından
//   POST /appstore/notifications  Apple      { signedPayload }        yenileme, iptal, iade (App Store Server Notifications v2)
import { createClient } from "npm:@supabase/supabase-js@2";
import { InvalidSignature, type Subscription, subscriptionFrom, verifyJWS } from "./jws.ts";

const secretKeys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
const admin = createClient(Deno.env.get("SUPABASE_URL")!, secretKeys.default ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } });
const BUNDLE_ID = "com.ilkerozdemir.socialworks";
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

const json = (body: unknown, status = 200) => Response.json(body, { status });
class Rejected extends Error {}

async function save(user: string | null, s: Subscription) {
  const { error } = await admin.rpc("save_subscription", {
    p_user: user, p_product: s.product, p_original: s.original, p_status: s.status, p_expires_at: s.expiresAt,
    p_signed_at: s.signedAt, p_environment: s.environment,
  });
  if (!error) return;
  if (error.message === "subscription_in_use") throw new Rejected(error.message);
  console.error("save_subscription", error.code, error.message);
  throw new Error("database_error");
}

async function verify(req: Request) {
  const token = req.headers.get("Authorization")?.replace(/^Bearer /, "") ?? "";
  const user = token ? (await admin.auth.getUser(token)).data.user?.id : null;
  if (!user) return json({ error: "not_authenticated" }, 401);
  const { transactions } = await req.json().catch(() => ({}));
  if (!Array.isArray(transactions) || transactions.length > 20) return json({ error: "invalid_request" }, 400);
  for (const jws of transactions) {
    const subscription = subscriptionFrom(verifyJWS(jws), null, BUNDLE_ID);
    if (!subscription) continue;
    // Satın alma, uygulamada o an açık olan SocialWorks hesabına bağlanır.
    if (subscription.user && subscription.user !== user) throw new Rejected("subscription_in_use");
    await save(user, subscription);
  }
  return json({ ok: true });
}

async function notification(req: Request) {
  const { signedPayload } = await req.json().catch(() => ({}));
  const { notificationType, subtype, data } = verifyJWS(signedPayload);
  console.log("notification", notificationType, subtype ?? "", data?.environment ?? "");
  if (!data?.signedTransactionInfo) return json({ ok: true }); // ör. TEST
  const renewal = data.signedRenewalInfo ? verifyJWS(data.signedRenewalInfo) : null;
  const subscription = subscriptionFrom(verifyJWS(data.signedTransactionInfo), renewal, BUNDLE_ID);
  if (subscription) await save(subscription.user && UUID.test(subscription.user) ? subscription.user : null, subscription);
  return json({ ok: true });
}

Deno.serve(async (req) => {
  const route = new URL(req.url).pathname.split("/").pop();
  try {
    if (req.method === "POST" && route === "verify") return await verify(req);
    if (req.method === "POST" && route === "notifications") return await notification(req);
    return json({ error: "not_found" }, 404);
  } catch (error) {
    if (error instanceof InvalidSignature) {
      console.error("signature", error.message);
      return json({ error: "invalid_transaction" }, 400);
    }
    if (error instanceof Rejected) return json({ error: error.message }, 409);
    console.error((error as Error).message);
    return json({ error: "server_error" }, 500); // Apple yeniden dener
  }
});
