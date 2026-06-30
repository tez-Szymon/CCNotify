import {
  createCipheriv,
  createDecipheriv,
  createHash,
  randomBytes,
  timingSafeEqual,
} from "node:crypto";

const DEVELOPMENT_SECRET = "ccnotify-development-key-not-for-production";

function encryptionKey() {
  const encoded = process.env.RELAY_ENCRYPTION_KEY;
  if (!encoded) {
    if (process.env.NODE_ENV === "production") {
      throw new Error("RELAY_ENCRYPTION_KEY is not configured");
    }
    return createHash("sha256").update(DEVELOPMENT_SECRET).digest();
  }

  const key = Buffer.from(encoded, "base64");
  if (key.length !== 32) throw new Error("RELAY_ENCRYPTION_KEY must be 32 bytes");
  return key;
}

export function encryptJSON(value: unknown) {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", encryptionKey(), iv);
  const ciphertext = Buffer.concat([
    cipher.update(JSON.stringify(value), "utf8"),
    cipher.final(),
  ]);
  const tag = cipher.getAuthTag();
  return Buffer.concat([iv, tag, ciphertext]).toString("base64url");
}

export function decryptJSON<T>(value: string): T {
  const payload = Buffer.from(value, "base64url");
  if (payload.length < 29) throw new Error("Encrypted payload is malformed");
  const iv = payload.subarray(0, 12);
  const tag = payload.subarray(12, 28);
  const ciphertext = payload.subarray(28);
  const decipher = createDecipheriv("aes-256-gcm", encryptionKey(), iv);
  decipher.setAuthTag(tag);
  const cleartext = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
  return JSON.parse(cleartext.toString("utf8")) as T;
}

export function randomToken(bytes = 32) {
  return randomBytes(bytes).toString("base64url");
}

export function tokenHash(token: string) {
  return createHash("sha256").update(token).digest("hex");
}

export function tokensMatch(token: string, expectedHash: string) {
  const actual = Buffer.from(tokenHash(token), "hex");
  const expected = Buffer.from(expectedHash, "hex");
  return actual.length === expected.length && timingSafeEqual(actual, expected);
}
