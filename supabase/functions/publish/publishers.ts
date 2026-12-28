// Platformlara yayın. Her çağrı işi bir sonraki bekleme noktasına kadar ilerletir ve ara adımı kaydeder;
// işçi yarıda kesilse bile kaldığı yerden sürer. Ağ ve saat dışarıdan verilir, böylece Node ile test edilir.
//
// Temel kural: aynı gönderi iki kez yayınlanmaz. Yayını başlatan istekten hemen önce `phase: "sent"` kaydedilir.
// Yanıt alınamazsa önce platforma yayınlanıp yayınlanmadığı sorulur; sorulamıyorsa yeniden gönderilmez.
//
// Kaynak (28 Aralık 2026'da kontrol edildi): Meta Content Publishing, Threads Posts, Pages API Posts,
// Reels Publishing API, YouTube videos.insert ve Resumable Uploads belgeleri.

export type Platform = "instagram" | "facebook" | "threads" | "youtube";

export interface Media { url: string; kind: "image" | "video"; bytes: number }

export interface Job {
  platform: Platform;
  externalId: string;
  token: string;
  kind: "feed" | "story" | "reels";
  caption: string;
  title: string;
  privacy: "public" | "unlisted" | "private";
  madeForKids: boolean;
  media: Media[];
}

export interface Progress {
  phase?: "sent";
  /** Kaydırmalı gönderinin öğeleri (Instagram/Threads kapsayıcısı ya da Facebook fotoğrafı). */
  items?: string[];
  creation?: string;
  videoId?: string;
  uploaded?: boolean;
  uploadUrl?: string;
}

export type Outcome = { done: { remoteId: string; permalink: string } } | { wait: number };

export interface Context {
  fetch: typeof fetch;
  save: (progress: Progress) => Promise<void>;
  /** Bu çalışmada kalan süre (ms). */
  timeLeft: () => number;
}

export class PublishError extends Error {
  retry: boolean;
  reconnect: boolean;
  /** İsteğin platforma ulaşıp ulaşmadığı belli değil. */
  ambiguous: boolean;
  code: string;
  constructor(code: string, detail = "", flags: { retry?: boolean; reconnect?: boolean; ambiguous?: boolean } = {}) {
    super(detail);
    this.code = code;
    this.retry = flags.retry ?? false;
    this.reconnect = flags.reconnect ?? false;
    this.ambiguous = flags.ambiguous ?? false;
  }
}

export function advance(job: Job, progress: Progress, ctx: Context): Promise<Outcome> {
  switch (job.platform) {
    case "instagram": return containers(job, progress, ctx, instagram(job));
    case "threads": return containers(job, progress, ctx, threads(job));
    case "facebook": return facebook(job, progress, ctx);
    case "youtube": return youtube(job, progress, ctx);
  }
}

// MARK: Meta ortak

async function request(ctx: Context, url: string, init: RequestInit): Promise<{ response: Response; text: string }> {
  try {
    const response = await ctx.fetch(url, { ...init, signal: AbortSignal.timeout(60_000) });
    return { response, text: await response.text() };
  } catch (error) {
    // Adres anahtar taşıyabilir; yalnızca hata türü yazılır.
    throw new PublishError("network", (error as Error).name, { retry: true, ambiguous: true });
  }
}

const parse = (text: string): any => {
  try {
    // Threads kimlikleri JS'in tam tutamayacağı büyüklükte sayı olarak dönebilir; metne çevrilir.
    return JSON.parse(text.replace(/"(user_id|id|post_id|video_id)"\s*:\s*(\d+)/g, '"$1":"$2"'));
  } catch {
    return null;
  }
};

async function meta(ctx: Context, url: string, fields: Record<string, string>, init?: RequestInit): Promise<any> {
  const { response, text } = init
    ? await request(ctx, url, init)
    : await request(ctx, url, { method: "POST", body: new URLSearchParams(fields) });
  const json = parse(text);
  if (response.ok && json && !json.error) return json;
  throw metaError(response.status, json?.error, json?.debug_info?.message);
}

const metaGet = (ctx: Context, url: string, query: Record<string, string>) =>
  meta(ctx, `${url}?${new URLSearchParams(query)}`, {}, { method: "GET" });

export function metaError(status: number, error: any, uploadMessage?: string): PublishError {
  const code = Number(error?.code ?? 0), sub = Number(error?.error_subcode ?? 0);
  const detail = String(error?.error_user_msg || error?.message || uploadMessage || `HTTP ${status}`);
  if (code === 190 || code === 102) return new PublishError("reconnect", detail, { reconnect: true });
  if (code === 9007 || sub === 2207027) return new PublishError("not_ready", detail, { retry: true });
  if (code === 9 || sub === 2207042) return new PublishError("daily_limit", detail);
  if ([4, 17, 32, 341, 613].includes(code)) return new PublishError("rate_limited", detail, { retry: true });
  if (code === 10 || (code >= 200 && code < 300)) return new PublishError("permission", detail);
  // 1 ve 2: "bilinmeyen/geçici hata". Platform işi yapıp yapmadığını söylemez.
  if (!error || status >= 500 || code === 1 || code === 2 || error.is_transient) {
    return new PublishError("platform_busy", detail, { retry: true, ambiguous: true });
  }
  return new PublishError("rejected", detail);
}

// MARK: Instagram ve Threads (kapsayıcı oluştur → işlenmesini bekle → yayınla)

interface ContainerAPI {
  base: string;
  createPath: string;
  publishPath: string;
  statusFields: string;
  status: (json: any) => string;
  problem: (json: any) => string;
  item: (media: Media) => Record<string, string>;
  single: () => Record<string, string>;
  carousel: (children: string[]) => Record<string, string>;
  maxItems: number;
}

function instagram(job: Job): ContainerAPI {
  if (job.media.length === 0) throw new PublishError("media_required");
  if (job.kind === "story" && job.media.length > 1) throw new PublishError("single_media_only");
  const url = (m: Media): Record<string, string> => m.kind === "video" ? { video_url: m.url } : { image_url: m.url };
  const [first] = job.media;
  return {
    base: "https://graph.instagram.com/v27.0", createPath: "media", publishPath: "media_publish",
    statusFields: "status_code,status", status: (j) => j.status_code ?? "", problem: (j) => j.status ?? "", maxItems: 20,
    item: (m) => ({ ...url(m), is_carousel_item: "true", ...(m.kind === "video" ? { media_type: "VIDEO" } : {}) }),
    single: () => job.kind === "story" ? { ...url(first), media_type: "STORIES" }
      : first.kind === "video" ? { ...url(first), media_type: "REELS", share_to_feed: "true", caption: job.caption }
      : { ...url(first), caption: job.caption },
    carousel: (children) => ({ media_type: "CAROUSEL", children: children.join(","), caption: job.caption }),
  };
}

function threads(job: Job): ContainerAPI {
  if (job.kind === "story") throw new PublishError("kind_unsupported");
  const fields = (m: Media): Record<string, string> => m.kind === "video"
    ? { media_type: "VIDEO", video_url: m.url } : { media_type: "IMAGE", image_url: m.url };
  return {
    base: "https://graph.threads.com/v1.0", createPath: "threads", publishPath: "threads_publish",
    statusFields: "status,error_message", status: (j) => j.status ?? "", problem: (j) => j.error_message ?? "", maxItems: 20,
    item: (m) => ({ ...fields(m), is_carousel_item: "true" }),
    single: () => ({ ...(job.media.length ? fields(job.media[0]) : { media_type: "TEXT" }), text: job.caption }),
    carousel: (children) => ({ media_type: "CAROUSEL", children: children.join(","), text: job.caption }),
  };
}

async function containers(job: Job, p: Progress, ctx: Context, api: ContainerAPI): Promise<Outcome> {
  if (job.media.length > api.maxItems) throw new PublishError("too_many_media");
  const token = { access_token: job.token };
  const create = async (fields: Record<string, string>): Promise<string> => {
    const { id } = await meta(ctx, `${api.base}/${job.externalId}/${api.createPath}`, { ...fields, ...token });
    if (!id) throw new PublishError("platform_busy", "Yanıtta kimlik yok", { retry: true });
    return id;
  };
  const status = async (id: string) => {
    const json = await metaGet(ctx, `${api.base}/${id}`, { fields: api.statusFields, ...token });
    const value = api.status(json);
    if (value === "ERROR") throw new PublishError("media_rejected", api.problem(json));
    return value;
  };
  const restart = async (): Promise<Outcome> => {
    delete p.items; delete p.creation; delete p.phase;
    await ctx.save(p);
    return { wait: 5 };
  };

  if (!p.creation) {
    if (job.media.length > 1) {
      p.items ??= [];
      for (const m of job.media.slice(p.items.length)) {
        p.items.push(await create(api.item(m)));
        await ctx.save(p);
      }
      for (const id of p.items) {
        const value = await status(id);
        if (value === "EXPIRED") return restart();
        if (value !== "FINISHED" && value !== "PUBLISHED") return { wait: 10 };
      }
      p.creation = await create(api.carousel(p.items));
    } else {
      p.creation = await create(api.single());
    }
    await ctx.save(p);
  }

  const state = await status(p.creation);
  if (state === "EXPIRED") {
    if (p.phase === "sent") throw new PublishError("result_unknown");
    return restart();
  }
  if (state !== "FINISHED" && state !== "PUBLISHED") return { wait: 10 };

  const finished = async (id: string): Promise<Outcome> => ({ done: { remoteId: id, permalink: await permalink(ctx, `${api.base}/${id}`, "permalink", job.token) } });
  // Önceki denemede yanıt kayboldu ama gönderi yayınlanmış. Threads aynı kapsayıcı için var olan gönderinin
  // kimliğini döndürür; Instagram'da kimlik öğrenilemez, bağlantısız kaydedilir.
  if (state === "PUBLISHED" && job.platform === "instagram") return { done: { remoteId: p.creation, permalink: "" } };

  p.phase = "sent";
  await ctx.save(p);
  try {
    const { id } = await meta(ctx, `${api.base}/${job.externalId}/${api.publishPath}`, { creation_id: p.creation, ...token });
    return await finished(id ?? p.creation);
  } catch (error) {
    if (error instanceof PublishError && !error.ambiguous) {
      delete p.phase; // Platform açıkça reddetti: yayınlanmadı.
      await ctx.save(p);
      if (error.code === "not_ready") return { wait: 15 };
    }
    throw error;
  }
}

async function permalink(ctx: Context, url: string, field: string, token: string): Promise<string> {
  try {
    const link = String((await metaGet(ctx, url, { fields: field, access_token: token }))[field] ?? "");
    return link.startsWith("/") ? `https://www.facebook.com${link}` : link;
  } catch {
    return ""; // Gönderi yayında; bağlantının okunamaması hata sayılmaz.
  }
}

// MARK: Facebook Sayfası

const FB = "https://graph.facebook.com/v27.0";

async function facebook(job: Job, p: Progress, ctx: Context): Promise<Outcome> {
  if (job.kind === "story") throw new PublishError("kind_unsupported");
  const token = { access_token: job.token }, page = `${FB}/${job.externalId}`;
  const videos = job.media.filter((m) => m.kind === "video"), images = job.media.filter((m) => m.kind === "image");
  if (videos.length > 1 || (videos.length && images.length)) throw new PublishError("mixed_media_unsupported");
  if (images.length > 10) throw new PublishError("too_many_media");

  const reelIsOut = async () => {
    const { status } = await metaGet(ctx, `${FB}/${p.videoId}`, { fields: "status", ...token });
    if (status?.video_status === "error") {
      throw new PublishError("media_rejected", status.processing_phase?.error?.message ?? status.publishing_phase?.error?.message ?? "");
    }
    return status?.publishing_phase?.publish_status === "published" || status?.publishing_phase?.status === "complete" ||
      status?.publishing_phase?.status === "completed";
  };
  const reelDone = async (): Promise<Outcome> =>
    ({ done: { remoteId: p.videoId!, permalink: await permalink(ctx, `${FB}/${p.videoId}`, "permalink_url", job.token) } });

  if (p.phase === "sent") {
    // Sayfa gönderilerinde "yayınlandı mı" sorusunun güvenilir yanıtı yok; Reels'te video durumu bunu söyler.
    if (!p.videoId) throw new PublishError("result_unknown");
    if (await reelIsOut()) return reelDone();
    throw new PublishError("result_unknown");
  }

  /** Gönderiyi görünür yapan son istek. */
  const send = async (path: string, fields: Record<string, string>): Promise<any> => {
    p.phase = "sent";
    await ctx.save(p);
    try {
      return await meta(ctx, `${page}/${path}`, { ...fields, ...token });
    } catch (error) {
      if (error instanceof PublishError) {
        if (error.ambiguous) throw p.videoId ? error : new PublishError("result_unknown", error.message);
        delete p.phase;
        await ctx.save(p);
      }
      throw error;
    }
  };
  const done = async (json: any): Promise<Outcome> => {
    const id = String(json.post_id ?? json.id ?? "");
    return { done: { remoteId: id, permalink: id ? await permalink(ctx, `${FB}/${id}`, "permalink_url", job.token) : "" } };
  };

  if (videos.length && job.kind === "reels") {
    if (!p.videoId) {
      p.videoId = String((await meta(ctx, `${page}/video_reels`, { upload_phase: "start", ...token })).video_id);
      await ctx.save(p);
    }
    if (!p.uploaded) {
      await meta(ctx, `https://rupload.facebook.com/video-upload/v27.0/${p.videoId}`, {},
        { method: "POST", headers: { Authorization: `OAuth ${job.token}`, file_url: videos[0].url } });
      p.uploaded = true;
      await ctx.save(p);
    }
    await send("video_reels", { upload_phase: "finish", video_id: p.videoId, video_state: "PUBLISHED", description: job.caption });
    return reelDone();
  }
  if (videos.length) {
    return done(await send("videos", { file_url: videos[0].url, description: job.caption, ...(job.title ? { title: job.title } : {}) }));
  }
  if (images.length === 1) return done(await send("photos", { url: images[0].url, caption: job.caption }));
  if (images.length > 1) {
    p.items ??= [];
    for (const m of images.slice(p.items.length)) {
      p.items.push(String((await meta(ctx, `${page}/photos`, { url: m.url, published: "false", ...token })).id));
      await ctx.save(p);
    }
    const attached = Object.fromEntries(p.items.map((id, i) => [`attached_media[${i}]`, JSON.stringify({ media_fbid: id })]));
    return done(await send("feed", { message: job.caption, ...attached }));
  }
  if (!job.caption.trim()) throw new PublishError("empty_post");
  const link = job.caption.match(/https?:\/\/[^\s]+/)?.[0];
  return done(await send("feed", { message: job.caption, ...(link ? { link } : {}) }));
}

// MARK: YouTube (devam ettirilebilir yükleme)

/** Google parçaların 256 KB'nin katı olmasını ister. Bellek sınırı nedeniyle video parça parça taşınır. */
export const CHUNK = 8 * 1024 * 1024;

async function youtube(job: Job, p: Progress, ctx: Context): Promise<Outcome> {
  if (job.kind === "story") throw new PublishError("kind_unsupported");
  if (job.media.length !== 1 || job.media[0].kind !== "video") throw new PublishError("video_required");
  const [video] = job.media;
  if (!(video.bytes > 0)) throw new PublishError("media_missing");
  const auth = { Authorization: `Bearer ${job.token}` };
  const done = (json: any): Outcome => ({ done: { remoteId: json.id, permalink: `https://www.youtube.com/watch?v=${json.id}` } });
  const restart = async (): Promise<Outcome> => { delete p.uploadUrl; await ctx.save(p); return { wait: 5 }; };

  /** Yükleme oturumuna yazar ya da durumunu sorar. Dönen: tamamlanan video, sıradaki bayt ya da oturumun bittiği. */
  const put = async (headers: Record<string, string>, body?: Uint8Array<ArrayBuffer>) => {
    const { response, text } = await request(ctx, p.uploadUrl!, { method: "PUT", headers: { ...auth, ...headers }, body });
    if (response.status === 308) {
      const range = response.headers.get("Range")?.match(/bytes=0-(\d+)/);
      return { next: range ? Number(range[1]) + 1 : 0 };
    }
    if (response.ok) return { video: parse(text) };
    if (response.status === 404 || response.status === 410) return { gone: true };
    throw googleError(response.status, parse(text));
  };

  let offset = 0;
  if (p.uploadUrl) {
    const state = await put({ "Content-Range": `bytes */${video.bytes}` });
    if (state.video) return done(state.video);
    if (state.gone) {
      if (p.phase === "sent") throw new PublishError("result_unknown");
      return restart();
    }
    offset = state.next!;
  } else {
    const { response, text } = await request(ctx, "https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status", {
      method: "POST",
      headers: { ...auth, "Content-Type": "application/json; charset=UTF-8",
        "X-Upload-Content-Length": String(video.bytes), "X-Upload-Content-Type": "video/mp4" },
      body: JSON.stringify({
        snippet: { title: job.title, description: job.caption, categoryId: "22" },
        status: { privacyStatus: job.privacy, selfDeclaredMadeForKids: job.madeForKids },
      }),
    });
    const location = response.headers.get("Location");
    if (!response.ok || !location) throw googleError(response.status, parse(text));
    p.uploadUrl = location;
    await ctx.save(p);
  }

  while (offset < video.bytes) {
    if (ctx.timeLeft() < 30_000) return { wait: 1 };
    const end = Math.min(offset + CHUNK, video.bytes);
    const chunk = await readRange(ctx, video.url, offset, end);
    if (end === video.bytes && p.phase !== "sent") { p.phase = "sent"; await ctx.save(p); }
    const state = await put({ "Content-Range": `bytes ${offset}-${end - 1}/${video.bytes}`, "Content-Type": "video/mp4" }, chunk);
    if (state.video) return done(state.video);
    if (state.gone) {
      if (p.phase === "sent") throw new PublishError("result_unknown");
      return restart();
    }
    if (state.next! <= offset) throw new PublishError("platform_busy", "Yükleme ilerlemedi", { retry: true, ambiguous: true });
    offset = state.next!;
  }
  return { wait: 10 }; // Tüm baytlar gitti, yanıt henüz yok; sonraki bakışta oturumun durumu sorulur.
}

async function readRange(ctx: Context, url: string, start: number, end: number): Promise<Uint8Array<ArrayBuffer>> {
  let response: Response, bytes: Uint8Array<ArrayBuffer>;
  try {
    response = await ctx.fetch(url, { headers: { Range: `bytes=${start}-${end - 1}` }, signal: AbortSignal.timeout(60_000) });
    if (response.status !== 206 && !(response.ok && start === 0)) {
      await response.body?.cancel();
      throw new PublishError("media_missing", `HTTP ${response.status}`, { retry: response.status >= 500 });
    }
    bytes = new Uint8Array(await response.arrayBuffer());
  } catch (error) {
    if (error instanceof PublishError) throw error;
    throw new PublishError("network", (error as Error).name, { retry: true });
  }
  if (bytes.length !== end - start) throw new PublishError("media_missing", "Dosya boyutu uyuşmuyor");
  return bytes;
}

export function googleError(status: number, json: any): PublishError {
  const reason = json?.error?.errors?.[0]?.reason ?? "", detail = String(json?.error?.message ?? `HTTP ${status}`);
  if (status === 401) return new PublishError("reconnect", detail, { reconnect: true });
  if (["quotaExceeded", "uploadLimitExceeded", "dailyLimitExceeded"].includes(reason)) return new PublishError("daily_limit", detail);
  if (status === 429 || ["rateLimitExceeded", "userRateLimitExceeded"].includes(reason)) return new PublishError("rate_limited", detail, { retry: true });
  if (status >= 500) return new PublishError("platform_busy", detail, { retry: true, ambiguous: true });
  if (status === 403) return new PublishError("permission", detail);
  return new PublishError("rejected", detail);
}

// MARK: Anahtar yenileme

export interface FreshToken { accessToken: string; refreshToken: string | null; expiresAt: string }
export type Env = (name: string) => string | undefined;

export async function refreshToken(platform: Platform, token: string, env: Env, fetcher: typeof fetch): Promise<FreshToken> {
  const ctx = { fetch: fetcher } as Context;
  const at = (seconds: number) => new Date(Date.now() + seconds * 1000).toISOString();
  if (platform === "youtube") {
    const { response, text } = await request(ctx, "https://oauth2.googleapis.com/token", {
      method: "POST",
      body: new URLSearchParams({ grant_type: "refresh_token", refresh_token: token,
        client_id: env("GOOGLE_CLIENT_ID") ?? "", client_secret: env("GOOGLE_CLIENT_SECRET") ?? "" }),
    });
    const json = parse(text);
    if (response.ok && json?.access_token) {
      return { accessToken: json.access_token, refreshToken: json.refresh_token ?? null, expiresAt: at(json.expires_in ?? 3600) };
    }
    if (json?.error === "invalid_grant") throw new PublishError("reconnect", "", { reconnect: true });
    throw new PublishError(response.status >= 500 ? "platform_busy" : "rejected", String(json?.error ?? `HTTP ${response.status}`),
      { retry: response.status >= 500 });
  }
  const [url, grant] = platform === "instagram"
    ? ["https://graph.instagram.com/refresh_access_token", "ig_refresh_token"]
    : ["https://graph.threads.com/refresh_access_token", "th_refresh_token"];
  const json = await metaGet(ctx, url, { grant_type: grant, access_token: token });
  return { accessToken: json.access_token, refreshToken: null, expiresAt: at(json.expires_in ?? 5_184_000) };
}
