// Hesap bağlama. verify_jwt kapalı dağıtılır, çünkü /callback'i platform çağırır;
// /start ve /choose kullanıcı oturumunu burada kendisi doğrular.
//   POST /oauth/start    { platform, client_id }     -> { authorize_url }
//   GET  /oauth/callback ?state&code                 -> socialworks://connected?...
//   POST /oauth/choose   { choice_id, page_id }      -> { account_id }
import { createClient } from "npm:@supabase/supabase-js@2";
import { type Account, authorizeURL, exchange, isPlatform, OAuthError, providers } from "./providers.ts";

const projectURL = Deno.env.get("SUPABASE_URL")!;
const secretKeys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
const admin = createClient(projectURL, secretKeys.default ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } });
const redirectURI = `${projectURL}/functions/v1/oauth/callback`;
const env = (name: string) => Deno.env.get(name);

const known = new Set(["client_not_found", "account_in_other_client", "choice_expired"]);

async function rpc(name: string, args: Record<string, unknown>) {
  const { data, error } = await admin.rpc(name, args);
  if (error) {
    if (known.has(error.message)) throw new OAuthError(error.message);
    console.error("rpc", name, error.code, error.message);
    throw new Error("database_error");
  }
  return data;
}

async function sha256(text: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

const json = (body: unknown, status = 200) => Response.json(body, { status });

const toApp = (query: Record<string, string>) =>
  new Response(null, { status: 302, headers: {
    Location: `socialworks://connected?${new URLSearchParams(query)}`, "Cache-Control": "no-store",
  } });

const reason = (error: unknown) => {
  if (error instanceof OAuthError) return error.message;
  console.error(error);
  return "server_error";
};

async function userID(req: Request): Promise<string | null> {
  const token = req.headers.get("Authorization")?.replace(/^Bearer /, "");
  if (!token) return null;
  const { data } = await admin.auth.getUser(token);
  return data.user?.id ?? null;
}

async function start(user: string, body: any) {
  if (!isPlatform(body.platform) || typeof body.client_id !== "string") return json({ error: "invalid_request" }, 400);
  const state = crypto.randomUUID() + crypto.randomUUID();
  const url = authorizeURL(body.platform, state, redirectURI, env);
  await rpc("start_oauth", {
    p_user: user, p_client: body.client_id, p_platform: body.platform, p_state_hash: await sha256(state),
  });
  return json({ authorize_url: url });
}

async function callback(query: URLSearchParams) {
  try {
    const rows = await rpc("consume_oauth_state", { p_state_hash: await sha256(query.get("state") ?? "") });
    const state = rows?.[0];
    if (!state) return toApp({ status: "error", reason: "state_expired" });
    const code = query.get("code");
    if (!code) return toApp({ status: "error", reason: "denied" });

    const platform = state.platform;
    const accounts: Account[] = await exchange(platform, code, redirectURI, env);
    if (accounts.length > 1) {
      const choice = await rpc("save_oauth_choice", {
        p_user: state.user_id, p_client: state.client_id,
        p_pages: accounts.map((a) => ({ id: a.externalId, name: a.displayName, token: a.accessToken })),
      });
      return toApp({ status: "choose", choice });
    }
    const [account] = accounts;
    await rpc("save_connected_account", {
      p_user: state.user_id, p_client: state.client_id, p_platform: platform,
      p_external_id: account.externalId, p_handle: account.handle, p_display_name: account.displayName,
      p_access_token: account.accessToken, p_refresh_token: account.refreshToken,
      p_expires_at: account.expiresAt, p_scopes: providers[platform as keyof typeof providers].scopes,
    });
    return toApp({ status: "ok" });
  } catch (error) {
    return toApp({ status: "error", reason: reason(error) });
  }
}

async function choose(user: string, body: any) {
  const account = await rpc("finish_oauth_choice", {
    p_user: user, p_choice: body.choice_id, p_page_id: body.page_id, p_scopes: providers.facebook.scopes,
  });
  return json({ account_id: account });
}

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const route = url.pathname.split("/").pop();
  if (req.method === "GET" && route === "callback") return callback(url.searchParams);
  if (req.method !== "POST" || (route !== "start" && route !== "choose")) return json({ error: "not_found" }, 404);
  const user = await userID(req);
  if (!user) return json({ error: "not_authenticated" }, 401);
  try {
    const body = await req.json().catch(() => ({}));
    return await (route === "start" ? start(user, body) : choose(user, body));
  } catch (error) {
    const why = reason(error);
    return json({ error: why }, why === "server_error" ? 500 : 400);
  }
});
