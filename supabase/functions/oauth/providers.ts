// Platformların yetkilendirme akışları. Ağ ve ayarlar dışarıdan verilir, böylece Node ile test edilir.
// Kaynak (22 Aralık 2026'da kontrol edildi): Meta Instagram Business Login, Threads API, Facebook Login,
// Google OAuth 2.0 ve YouTube Data API belgeleri.

export type Platform = "instagram" | "facebook" | "threads" | "youtube";
export type Env = (name: string) => string | undefined;

export interface Account {
  externalId: string;
  handle: string;
  displayName: string;
  accessToken: string;
  refreshToken: string | null;
  expiresAt: string | null;
}

export class OAuthError extends Error {}

const GRAPH = "https://graph.facebook.com/v27.0";

interface Provider {
  idVar: string;
  secretVar: string;
  authorizeURL: string;
  separator: string;
  scopes: string[];
  extra?: Record<string, string>;
}

export const providers: Record<Platform, Provider> = {
  instagram: {
    idVar: "INSTAGRAM_APP_ID", secretVar: "INSTAGRAM_APP_SECRET",
    authorizeURL: "https://www.instagram.com/oauth/authorize", separator: ",",
    scopes: ["instagram_business_basic", "instagram_business_content_publish"],
    // Tarayıcıda açık kalan başka müşterinin oturumu bağlanmasın.
    extra: { force_reauth: "true" },
  },
  facebook: {
    idVar: "FACEBOOK_APP_ID", secretVar: "FACEBOOK_APP_SECRET",
    authorizeURL: "https://www.facebook.com/v27.0/dialog/oauth", separator: ",",
    scopes: ["pages_show_list", "pages_read_engagement", "pages_manage_posts"],
  },
  threads: {
    idVar: "THREADS_APP_ID", secretVar: "THREADS_APP_SECRET",
    authorizeURL: "https://threads.com/oauth/authorize", separator: ",",
    scopes: ["threads_basic", "threads_content_publish"],
  },
  youtube: {
    idVar: "GOOGLE_CLIENT_ID", secretVar: "GOOGLE_CLIENT_SECRET",
    authorizeURL: "https://accounts.google.com/o/oauth2/v2/auth", separator: " ",
    scopes: ["https://www.googleapis.com/auth/youtube.upload", "https://www.googleapis.com/auth/youtube.readonly"],
    // consent: yenileme anahtarı her bağlantıda gelsin. select_account: doğru Google hesabı seçilsin.
    extra: { access_type: "offline", prompt: "consent select_account" },
  },
};

export function isPlatform(value: unknown): value is Platform {
  return typeof value === "string" && Object.hasOwn(providers, value);
}

function credentials(platform: Platform, env: Env) {
  const { idVar, secretVar } = providers[platform];
  const id = env(idVar), secret = env(secretVar);
  if (!id || !secret) throw new OAuthError("platform_not_configured");
  return { id, secret };
}

export function authorizeURL(platform: Platform, state: string, redirectURI: string, env: Env): string {
  const p = providers[platform];
  const url = new URL(p.authorizeURL);
  url.search = new URLSearchParams({
    client_id: credentials(platform, env).id,
    redirect_uri: redirectURI,
    response_type: "code",
    scope: p.scopes.join(p.separator),
    state,
    ...p.extra,
  }).toString();
  return url.toString();
}

async function call(fetcher: typeof fetch, url: string, init?: RequestInit): Promise<any> {
  const response = await fetcher(url, init);
  const text = await response.text();
  if (!response.ok) {
    // Gövde günlükte hata ayıklamaya yeter; istekteki anahtarlar yazılmaz.
    console.error("platform error", new URL(url).host, response.status, text.slice(0, 300));
    throw new OAuthError("platform_error");
  }
  // Threads user_id'yi JS'in tam tutamayacağı büyüklükte sayı olarak döndürebilir; metne çevrilir.
  return JSON.parse(text.replace(/"(user_id|id)"\s*:\s*(\d+)/g, '"$1":"$2"'));
}

const form = (fields: Record<string, string>): RequestInit => ({ method: "POST", body: new URLSearchParams(fields) });
const get = (url: string, query: Record<string, string>) => `${url}?${new URLSearchParams(query)}`;
// Instagram bazı yanıtları {"data":[{...}]} içinde döndürür.
const unwrap = (json: any) => Array.isArray(json?.data) ? json.data[0] : json;
const expiry = (seconds: unknown) =>
  typeof seconds === "number" ? new Date(Date.now() + seconds * 1000).toISOString() : null;

/** Kodu anahtara çevirir. Facebook birden çok Sayfa döndürebilir; diğerleri tek hesap döndürür. */
export async function exchange(
  platform: Platform, code: string, redirectURI: string, env: Env, fetcher: typeof fetch = fetch,
): Promise<Account[]> {
  const { id, secret } = credentials(platform, env);
  const codeFields = {
    client_id: id, client_secret: secret, grant_type: "authorization_code", redirect_uri: redirectURI, code,
  };

  switch (platform) {
    case "instagram": {
      const short = unwrap(await call(fetcher, "https://api.instagram.com/oauth/access_token", form(codeFields)));
      requireScopes(short.permissions, platform);
      const long = await call(fetcher, get("https://graph.instagram.com/access_token",
        { grant_type: "ig_exchange_token", client_secret: secret, access_token: short.access_token }));
      const me = unwrap(await call(fetcher, get("https://graph.instagram.com/v27.0/me",
        { fields: "user_id,username", access_token: long.access_token })));
      return [{ externalId: String(me.user_id), handle: me.username ?? "", displayName: me.username ?? "",
        accessToken: long.access_token, refreshToken: null, expiresAt: expiry(long.expires_in) }];
    }
    case "threads": {
      const short = await call(fetcher, "https://graph.threads.com/oauth/access_token", form(codeFields));
      const long = await call(fetcher, get("https://graph.threads.com/access_token",
        { grant_type: "th_exchange_token", client_secret: secret, access_token: short.access_token }));
      const me = await call(fetcher, get(`https://graph.threads.com/v1.0/${short.user_id}`,
        { fields: "id,username,name", access_token: long.access_token }));
      return [{ externalId: String(me.id), handle: me.username ?? "", displayName: me.name ?? me.username ?? "",
        accessToken: long.access_token, refreshToken: null, expiresAt: expiry(long.expires_in) }];
    }
    case "facebook": {
      const short = await call(fetcher, `${GRAPH}/oauth/access_token`, form(codeFields));
      const long = await call(fetcher, get(`${GRAPH}/oauth/access_token`, {
        grant_type: "fb_exchange_token", client_id: id, client_secret: secret, fb_exchange_token: short.access_token,
      }));
      const pages: any[] = [];
      let after: string | undefined;
      do {
        const query: Record<string, string> = { fields: "id,name,access_token,tasks", limit: "100", access_token: long.access_token };
        if (after) query.after = after;
        const batch = await call(fetcher, get(`${GRAPH}/me/accounts`, query));
        pages.push(...(batch.data ?? []));
        after = batch.paging?.next ? batch.paging.cursors?.after : undefined;
      } while (after);
      // Yalnızca içerik yayınlama yetkisi olan Sayfalar. Sayfa anahtarlarının bitiş tarihi yok.
      const usable = pages.filter((p) => p.access_token && (p.tasks ?? []).includes("CREATE_CONTENT"));
      if (usable.length === 0) throw new OAuthError("no_page");
      return usable.map((p) => ({ externalId: String(p.id), handle: "", displayName: p.name ?? "",
        accessToken: p.access_token, refreshToken: null, expiresAt: null }));
    }
    case "youtube": {
      const token = await call(fetcher, "https://oauth2.googleapis.com/token", form(codeFields));
      requireScopes(token.scope, platform);
      if (!token.refresh_token) throw new OAuthError("platform_error");
      const list = await call(fetcher, get("https://youtube.googleapis.com/youtube/v3/channels", { part: "snippet", mine: "true" }),
        { headers: { Authorization: `Bearer ${token.access_token}` } });
      const channel = list.items?.[0];
      if (!channel) throw new OAuthError("no_channel");
      return [{ externalId: channel.id, handle: (channel.snippet?.customUrl ?? "").replace(/^@/, ""),
        displayName: channel.snippet?.title ?? "", accessToken: token.access_token,
        refreshToken: token.refresh_token, expiresAt: expiry(token.expires_in) }];
    }
  }
}

/** İzin ekranında bazı izinler kapatılabilir; eksikse yayın sonradan başarısız olacağından hemen bildirilir. */
function requireScopes(granted: unknown, platform: Platform) {
  const list = Array.isArray(granted) ? granted : String(granted ?? "").split(/[\s,]+/);
  if (!providers[platform].scopes.every((s) => list.includes(s))) throw new OAuthError("missing_permission");
}
