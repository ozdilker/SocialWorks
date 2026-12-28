// Kuyruk işçisi: zamanı gelen hedefleri alır, `publishers.ts` ile ilerletir, sonucu yazar.
// Veritabanı ve depo dışarıdan verilir, böylece Node ile test edilir.
import { advance, type Env, type Job, type Progress, PublishError, refreshToken } from "./publishers.ts";

export interface Deps {
  rpc: (name: string, args: Record<string, unknown>) => Promise<any>;
  /** Depodaki dosyalar için süreli, herkese açık adresler (aynı sırayla). */
  sign: (paths: string[]) => Promise<string[]>;
  fetch: typeof fetch;
  env: Env;
  now?: () => number;
  sleep?: (ms: number) => Promise<void>;
}

/** Aynı anda en çok bu kadar hedef; YouTube parçaları bellekte tutulduğu için küçük. */
const BATCH = 4;
/** İşçinin süre bütçesinden uzun: iki işçi aynı hedefi birlikte yürütemez. */
export const LOCK_SECONDS = 240;
const MAX_ATTEMPTS = 6;
/** Platform medyayı bu sürede işleyemezse vazgeçilir. */
const STUCK_MS = 60 * 60_000;
const backoff = (attempts: number) => [60, 120, 300, 900, 1800][Math.min(attempts, 5) - 1];

export async function runQueue(deps: Deps, budgetMs: number): Promise<number> {
  const now = deps.now ?? Date.now, deadline = now() + budgetMs;
  let handled = 0;
  while (deadline - now() > 20_000) {
    const claimed: any[] = await deps.rpc("claim_publish_targets", { p_limit: BATCH, p_lock_seconds: LOCK_SECONDS });
    if (claimed.length === 0) break;
    // Biri beklenmedik biçimde çökerse diğerleri sürer; kilidi dolunca o hedef yeniden denenir.
    const results = await Promise.allSettled(claimed.map((target) => runTarget(target, deps, deadline)));
    for (const r of results) if (r.status === "rejected") console.error("target crashed", (r.reason as Error)?.message);
    handled += claimed.length;
  }
  return handled;
}

class LockLost extends Error {}

async function runTarget(target: any, deps: Deps, deadline: number): Promise<void> {
  const now = deps.now ?? Date.now, sleep = deps.sleep ?? ((ms) => new Promise((r) => setTimeout(r, ms)));
  const progress: Progress = target.progress ?? {};
  const settle = (status: string, fields: { attempts?: number; retryIn?: number; code?: string; detail?: string; remoteId?: string; permalink?: string } = {}) =>
    deps.rpc("settle_publish_target", {
      p_target: target.id, p_lock: target.lock_id, p_status: status, p_progress: progress,
      p_attempts: fields.attempts ?? target.attempts, p_retry_in: fields.retryIn ?? 0,
      p_error_code: fields.code ?? null, p_error: fields.detail || null,
      p_remote_id: fields.remoteId ?? null, p_permalink: fields.permalink ?? null,
    });

  try {
    const job = await prepare(target, deps);
    const ctx = {
      fetch: deps.fetch,
      timeLeft: () => deadline - now(),
      save: async (p: Progress) => {
        const saved = await deps.rpc("save_publish_progress", { p_target: target.id, p_lock: target.lock_id, p_progress: p });
        if (!saved) throw new LockLost();
      },
    };
    while (true) {
      const outcome = await advance(job, progress, ctx);
      if ("done" in outcome) {
        await settle("published", { remoteId: outcome.done.remoteId, permalink: outcome.done.permalink });
        return;
      }
      if (now() - Date.parse(target.started_at) > STUCK_MS) {
        throw new PublishError(progress.phase === "sent" ? "result_unknown" : "processing_timeout");
      }
      if (now() + outcome.wait * 1000 > deadline - 15_000) {
        await settle("publishing", { retryIn: outcome.wait });
        return;
      }
      await sleep(outcome.wait * 1000);
    }
  } catch (error) {
    if (error instanceof LockLost) return;
    if (!(error instanceof PublishError)) {
      console.error("publish", target.platform, (error as Error)?.message);
      error = new PublishError("server_error", "", { retry: true, ambiguous: true });
    }
    const failure = error as PublishError, attempts = target.attempts + 1;
    if (failure.reconnect) await deps.rpc("mark_account_needs_reconnect", { p_account: target.account_id });
    if (failure.retry && attempts < MAX_ATTEMPTS) {
      // Yayın isteği gitmiş olabilir: 'queued' olursa kullanıcı iptal edip yeniden paylaşabilirdi.
      await settle(progress.phase === "sent" ? "publishing" : "queued",
        { attempts, retryIn: backoff(attempts), code: failure.code, detail: failure.message });
    } else {
      const unknown = progress.phase === "sent" && failure.ambiguous;
      await settle("failed", { attempts, code: unknown ? "result_unknown" : failure.code, detail: failure.message });
    }
  }
}

async function prepare(target: any, deps: Deps): Promise<Job> {
  if (!target.access_token) throw new PublishError("reconnect", "", { reconnect: true });
  if (target.media.some((m: any) => m.bytes === null)) throw new PublishError("media_missing");
  let token: string = target.access_token;
  // Google anahtarı bir saat geçerli; yayından önce yenilenir.
  if (target.platform === "youtube" && !(Date.parse(target.expires_at) > (deps.now ?? Date.now)() + 10 * 60_000)) {
    if (!target.refresh_token) throw new PublishError("reconnect", "", { reconnect: true });
    const fresh = await refreshToken("youtube", target.refresh_token, deps.env, deps.fetch);
    await deps.rpc("update_account_token", {
      p_account: target.account_id, p_access: fresh.accessToken, p_refresh: fresh.refreshToken, p_expires_at: fresh.expiresAt,
    });
    token = fresh.accessToken;
  }
  const urls = target.media.length ? await deps.sign(target.media.map((m: any) => m.path)) : [];
  return {
    platform: target.platform, externalId: target.external_id, token, kind: target.kind, caption: target.caption,
    title: target.title, privacy: target.privacy, madeForKids: target.made_for_kids,
    media: target.media.map((m: any, i: number) => ({ url: urls[i], kind: m.kind, bytes: m.bytes })),
  };
}

/** Saatlik bakım: süresi yaklaşan anahtarlar ve gerekmeyen dosyalar. */
export async function maintain(deps: Deps, remove: (paths: string[]) => Promise<void>): Promise<{ refreshed: number; deleted: number }> {
  let refreshed = 0;
  for (const t of await deps.rpc("tokens_to_refresh", { p_limit: 50 })) {
    try {
      const fresh = await refreshToken(t.platform, t.access_token, deps.env, deps.fetch);
      await deps.rpc("update_account_token", {
        p_account: t.account_id, p_access: fresh.accessToken, p_refresh: null, p_expires_at: fresh.expiresAt,
      });
      refreshed++;
    } catch (error) {
      console.error("refresh", t.platform, (error as PublishError).code ?? "error");
      if ((error as PublishError).reconnect) await deps.rpc("mark_account_needs_reconnect", { p_account: t.account_id });
    }
  }
  const paths: string[] = await deps.rpc("media_to_delete", { p_limit: 100 });
  if (paths.length) {
    // Önce işaretle: silme yarıda kalırsa dosyası eksik gönderi yeniden denenemesin.
    await deps.rpc("mark_media_deleted", { p_paths: paths });
    await remove(paths);
  }
  return { refreshed, deleted: paths.length };
}
