// Çalıştırma: npx deno test --allow-env --no-lock --node-modules-dir=none supabase/tests/appstore.test.ts
// Apple'ınkiyle aynı yapıda (P-384 kök ve ara, P-256 yaprak) geçici bir zincir üretir; Apple'a bağlanmaz.
import assert from "node:assert/strict";
import * as x509 from "npm:@peculiar/x509@1.14.0";
import { APPLE_ROOT_G3, InvalidSignature, subscriptionFrom, verifyJWS } from "../functions/appstore/jws.ts";
import { revokeApple } from "../functions/account/apple.ts";

const keys = (namedCurve: string) =>
  crypto.subtle.generateKey({ name: "ECDSA", namedCurve }, true, ["sign", "verify"]) as Promise<CryptoKeyPair>;
const b64 = (data: ArrayBuffer | string) =>
  btoa(typeof data === "string" ? data : String.fromCharCode(...new Uint8Array(data))).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
const NOW = Date.parse("2026-12-28T10:00:00Z"), HOUR = 3_600_000;
const dates = { notBefore: new Date(NOW - 1000 * HOUR), notAfter: new Date(NOW + 1000 * HOUR) };
const marker = (oid: string) => new x509.Extension(oid, false, new Uint8Array([5, 0]));

async function chain({ leafOID = "1.2.840.113635.100.6.11.1" } = {}) {
  const [root, middle, leaf] = [await keys("P-384"), await keys("P-384"), await keys("P-256")];
  const signingAlgorithm = { name: "ECDSA", hash: "SHA-384" };
  const rootCert = await x509.X509CertificateGenerator.createSelfSigned({ name: "CN=Kok", keys: root, signingAlgorithm, ...dates });
  const middleCert = await x509.X509CertificateGenerator.create({ subject: "CN=Ara", issuer: "CN=Kok", publicKey: middle.publicKey,
    signingKey: root.privateKey, signingAlgorithm, extensions: [marker("1.2.840.113635.100.6.2.1")], ...dates });
  const leafCert = await x509.X509CertificateGenerator.create({ subject: "CN=Yaprak", issuer: "CN=Ara", publicKey: leaf.publicKey,
    signingKey: middle.privateKey, signingAlgorithm, extensions: [marker(leafOID)], ...dates });
  const text = (c: x509.X509Certificate) => c.toString("base64");
  const x5c = [leafCert, middleCert, rootCert].map(text);
  const sign = async (payload: unknown) => {
    const content = `${b64(JSON.stringify({ alg: "ES256", x5c }))}.${b64(JSON.stringify(payload))}`;
    return `${content}.${b64(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, leaf.privateKey, new TextEncoder().encode(content)))}`;
  };
  return { sign, root: text(rootCert) };
}
const refuses = (run: () => unknown, reason: string) =>
  assert.throws(run, (e: unknown) => e instanceof InvalidSignature && e.message === reason, reason);

Deno.test("gömülü kök, Apple Root CA - G3'tür", async () => {
  const digest = new Uint8Array(await new x509.X509Certificate(APPLE_ROOT_G3).getThumbprint("SHA-256"));
  assert.equal([...digest].map((b) => b.toString(16).padStart(2, "0")).join(""),
    "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179");
});

Deno.test("geçerli imza kabul edilir; başka kök, bozuk içerik, yanlış amaç ve süresi geçmiş zincir reddedilir", async () => {
  const good = await chain(), jws = await good.sign({ signedDate: NOW, a: 1 });
  assert.deepEqual(verifyJWS(jws, good.root), { signedDate: NOW, a: 1 });
  refuses(() => verifyJWS(jws), "untrusted_chain");
  const [head, , signature] = jws.split(".");
  refuses(() => verifyJWS(`${head}.${b64(JSON.stringify({ signedDate: NOW, a: 2 }))}.${signature}`, good.root), "bad_signature");
  const other = await chain({ leafOID: "1.2.3.4" });
  refuses(() => verifyJWS("a.b", good.root), "malformed");
  const wrong = await other.sign({ signedDate: NOW });
  refuses(() => verifyJWS(wrong, other.root), "wrong_purpose");
  const late = await good.sign({ signedDate: NOW + 5000 * HOUR });
  refuses(() => verifyJWS(late, good.root), "expired_chain");
  refuses(() => verifyJWS(undefined), "not_a_jws");
});

const transaction = {
  bundleId: "com.app", type: "Auto-Renewable Subscription", productId: "p", originalTransactionId: "1", appAccountToken: "ABC",
  expiresDate: NOW + HOUR, signedDate: NOW, environment: "Sandbox",
};
Deno.test("abonelik durumu işlemden çıkarılır", () => {
  const status = (extra: object, renewal: object | null = null) => subscriptionFrom({ ...transaction, ...extra }, renewal, "com.app", NOW)?.status;
  assert.equal(status({}), "active");
  assert.equal(status({ expiresDate: NOW - 1 }), "expired");
  assert.equal(status({ expiresDate: NOW - 1 }, { gracePeriodExpiresDate: NOW + HOUR }), "in_grace_period");
  assert.equal(status({ revocationDate: NOW }), "revoked");
  assert.equal(status({ isUpgraded: true }), undefined);
  assert.equal(status({ type: "Consumable" }), undefined);
  assert.equal(subscriptionFrom(transaction, null, "com.app", NOW)?.user, "abc");
  refuses(() => subscriptionFrom(transaction, null, "baska", NOW), "wrong_app");
});

Deno.test("Apple izni kaldırılır; anahtar girilmemişse atlanır", async () => {
  assert.equal(await revokeApple("k", () => undefined, () => assert.fail("istek atılmamalı")), false);
  const pair = await keys("P-256");
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey))))}\n-----END PRIVATE KEY-----`;
  const calls: [string, Record<string, string>][] = [];
  const ok = await revokeApple("kod", (n) => n === "APPLE_PRIVATE_KEY" ? pem : n, (async (url: string, init: RequestInit) => {
    calls.push([url, Object.fromEntries(init.body as URLSearchParams)]);
    return Response.json({ refresh_token: "r1" });
  }) as unknown as typeof fetch);
  assert.equal(ok, true);
  assert.equal(calls[0][1].code, "kod");
  assert.deepEqual([calls[1][0], calls[1][1].token], ["https://appleid.apple.com/auth/revoke", "r1"]);
  assert.equal(calls[0][1].client_secret.split(".").length, 3);
});
