// App Store'un imzaladığı veriyi (JWS) doğrular: sertifika zinciri Apple Root CA - G3'e bağlanmalı.
// İmzalar saf JS ile denetlenir; Edge çalışma ortamının WebCrypto'su P-384 + SHA-256 birleşimini her sürümde desteklemiyor.
import { X509Certificate } from "npm:@peculiar/x509@1.14.0";
import { p256, p384 } from "npm:@noble/curves@1.9.7/nist";
import { sha256, sha384 } from "npm:@noble/hashes@1.8.0/sha2";

export const APPLE_ROOT_G3 = `
MIICQzCCAcmgAwIBAgIILcX8iNLFS5UwCgYIKoZIzj0EAwMwZzEbMBkGA1UEAwwSQXBwbGUgUm9vdCBDQSAtIEczMSYwJAYDVQQLDB1BcHBsZSBDZXJ0aWZp
Y2F0aW9uIEF1dGhvcml0eTETMBEGA1UECgwKQXBwbGUgSW5jLjELMAkGA1UEBhMCVVMwHhcNMTQwNDMwMTgxOTA2WhcNMzkwNDMwMTgxOTA2WjBnMRswGQYD
VQQDDBJBcHBsZSBSb290IENBIC0gRzMxJjAkBgNVBAsMHUFwcGxlIENlcnRpZmljYXRpb24gQXV0aG9yaXR5MRMwEQYDVQQKDApBcHBsZSBJbmMuMQswCQYD
VQQGEwJVUzB2MBAGByqGSM49AgEGBSuBBAAiA2IABJjpLz1AcqTtkyJygRMc3RCV8cWjTnHcFBbZDuWmBSp3ZHtfTjjTuxxEtX/1H7YyYl3J6YRbTzBPEVoA
/VhYDKX1DyxNB0cTddqXl5dvMVztK517IDvYuVTZXpmkOlEKMaNCMEAwHQYDVR0OBBYEFLuw3qFYM4iapIqZ3r6966/ayySrMA8GA1UdEwEB/wQFMAMBAf8w
DgYDVR0PAQH/BAQDAgEGMAoGCCqGSM49BAMDA2gAMGUCMQCD6cHEFl4aXTQY2e3v9GwOAEZLuN+yRhHFD/3meoyhpmvOwgPUnPWTxnS4at+qIxUCMG1mihDK
1A3UT82NQz60imOlM27jbdoXt2QfyFMm+YhidDkLF1vLUagM6BgD56KyKA==`.replace(/\s/g, "");

export class InvalidSignature extends Error {}

/** Apple'ın bu iş için ayırdığı uzantılar: başka amaçlı bir Apple sertifikası kabul edilmez. */
const LEAF_OID = "1.2.840.113635.100.6.11.1", INTERMEDIATE_OID = "1.2.840.113635.100.6.2.1";

const bytes = (b64url: string) => Uint8Array.from(atob(b64url.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0));

/** Sertifikanın eğrisi ve sıkıştırılmamış açık anahtarı (SPKI'nin son 65 ya da 97 baytı). */
function publicKey(cert: X509Certificate) {
  const name = (cert.publicKey.algorithm as { namedCurve?: string }).namedCurve;
  const curve = name === "P-384" ? p384 : name === "P-256" ? p256 : null;
  if (!curve) throw new InvalidSignature("unsupported_key");
  return { curve, key: new Uint8Array(cert.publicKey.rawData).slice(name === "P-384" ? -97 : -65) };
}

function isSignedBy(cert: X509Certificate, issuer: X509Certificate): boolean {
  // Ham DER: SEQUENCE { tbsCertificate, signatureAlgorithm, signature }
  const raw = new Uint8Array(cert.rawData);
  const { start } = element(raw, 0), tbs = element(raw, start);
  const hash = (cert.signatureAlgorithm as { hash?: { name?: string } }).hash?.name;
  const digest = hash === "SHA-384" ? sha384 : hash === "SHA-256" ? sha256 : null;
  if (!digest) return false;
  const { curve, key } = publicKey(issuer);
  // OpenSSL ile uyumlu: ECDSA imzasının büyük "s" değeri de geçerlidir.
  return curve.verify(new Uint8Array(cert.signature), digest(raw.slice(start, tbs.end)), key, { format: "der", lowS: false, prehash: false });
}

function element(der: Uint8Array, at: number): { start: number; end: number } {
  let length = der[at + 1], start = at + 2;
  if (length & 0x80) {
    const count = length & 0x7f;
    length = 0;
    for (let i = 0; i < count; i++) length = length * 256 + der[start++];
  }
  return { start, end: start + length };
}

/** İçeriği yalnızca imza ve zincir doğruysa döndürür. `root` testler içindir. */
export function verifyJWS(jws: unknown, root = APPLE_ROOT_G3): Record<string, any> {
  try {
    if (typeof jws !== "string") throw new InvalidSignature("not_a_jws");
    const [head, body, signature] = jws.split(".");
    const text = (part: string) => JSON.parse(new TextDecoder().decode(bytes(part)));
    const header = text(head), payload = text(body);
    if (header.alg !== "ES256" || header.x5c?.length !== 3) throw new InvalidSignature("unexpected_header");
    // Zincirin son halkası gönderilenden değil, gömülü kökten alınır.
    const leaf = new X509Certificate(header.x5c[0]), intermediate = new X509Certificate(header.x5c[1]), anchor = new X509Certificate(root);
    if (!isSignedBy(leaf, intermediate) || !isSignedBy(intermediate, anchor)) throw new InvalidSignature("untrusted_chain");
    if (!leaf.getExtension(LEAF_OID) || !intermediate.getExtension(INTERMEDIATE_OID)) throw new InvalidSignature("wrong_purpose");
    const signedAt = new Date(payload.signedDate);
    for (const cert of [leaf, intermediate]) {
      if (!(cert.notBefore <= signedAt && signedAt <= cert.notAfter)) throw new InvalidSignature("expired_chain");
    }
    const { curve, key } = publicKey(leaf);
    const message = sha256(new TextEncoder().encode(`${head}.${body}`));
    if (curve !== p256 || !p256.verify(bytes(signature), message, key, { format: "compact", lowS: false, prehash: false })) {
      throw new InvalidSignature("bad_signature");
    }
    return payload;
  } catch (error) {
    throw error instanceof InvalidSignature ? error : new InvalidSignature("malformed");
  }
}

export interface Subscription {
  user: string | null;
  product: string;
  original: string;
  status: "active" | "in_grace_period" | "expired" | "revoked";
  expiresAt: string;
  signedAt: string;
  environment: string;
}

/** İşlem (ve varsa yenileme bilgisi) aboneliğin son durumuna çevrilir. null: abonelikle ilgisi yok. */
export function subscriptionFrom(transaction: Record<string, any>, renewal: Record<string, any> | null, bundleID: string,
  now = Date.now()): Subscription | null {
  if (transaction.bundleId !== bundleID) throw new InvalidSignature("wrong_app");
  // Yükseltilen eski işlemin yerini aynı aboneliğin yeni işlemi alır.
  if (transaction.type !== "Auto-Renewable Subscription" || transaction.isUpgraded) return null;
  const grace = renewal?.gracePeriodExpiresDate ?? 0, ends = Math.max(transaction.expiresDate, grace);
  return {
    user: transaction.appAccountToken?.toLowerCase() ?? null,
    product: transaction.productId,
    original: transaction.originalTransactionId,
    status: transaction.revocationDate ? "revoked" : transaction.expiresDate > now ? "active" : grace > now ? "in_grace_period" : "expired",
    expiresAt: new Date(ends).toISOString(),
    signedAt: new Date(Math.max(transaction.signedDate, renewal?.signedDate ?? 0)).toISOString(),
    environment: transaction.environment,
  };
}
