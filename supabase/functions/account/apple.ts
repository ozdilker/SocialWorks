// Apple ile giriş iznini kaldırır. Gerekenler (Supabase secrets): APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY (.p8 içeriği).
const CLIENT_ID = "com.ilkerozdemir.socialworks";

const base64url = (data: Uint8Array | string) =>
  btoa(typeof data === "string" ? data : String.fromCharCode(...data)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");

async function clientSecret(team: string, keyID: string, pem: string, now: number) {
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----|\\n|\s/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const content = [{ alg: "ES256", kid: keyID }, { iss: team, iat: now, exp: now + 300, aud: "https://appleid.apple.com", sub: CLIENT_ID }]
    .map((part) => base64url(JSON.stringify(part))).join(".");
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(content));
  return `${content}.${base64url(new Uint8Array(signature))}`;
}

export async function revokeApple(code: string, env: (name: string) => string | undefined, fetcher: typeof fetch = fetch): Promise<boolean> {
  const [team, keyID, pem] = ["APPLE_TEAM_ID", "APPLE_KEY_ID", "APPLE_PRIVATE_KEY"].map(env);
  if (!team || !keyID || !pem) return false;
  const credentials = { client_id: CLIENT_ID, client_secret: await clientSecret(team, keyID, pem, Math.floor(Date.now() / 1000)) };
  const post = (path: string, fields: Record<string, string>) =>
    fetcher(`https://appleid.apple.com/auth/${path}`, { method: "POST", body: new URLSearchParams({ ...credentials, ...fields }) });

  const exchanged = await post("token", { grant_type: "authorization_code", code });
  const tokens = await exchanged.json();
  if (!exchanged.ok) throw new Error(tokens.error ?? `HTTP ${exchanged.status}`);
  const revoked = await post("revoke", { token: tokens.refresh_token, token_type_hint: "refresh_token" });
  if (!revoked.ok) throw new Error(`HTTP ${revoked.status}`);
  return true;
}
