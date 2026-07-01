import { randomInt, randomUUID } from "node:crypto";
import { decryptJSON, encryptJSON, randomToken, tokenHash } from "@/lib/crypto";
import type { PushSubscriptionRecord } from "@/lib/schemas";
import { storeDelete, storeGet, storeSet } from "@/lib/store";

const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const PAIRING_TTL = 600;

export type PairingRecord = {
  subscription: PushSubscriptionRecord;
  createdAt: string;
  viewerTokenHash: string;
};

export type ChannelRecord = PairingRecord & { tokenHash: string };

function pairingCode() {
  return Array.from({ length: 8 }, () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join("");
}

export async function startPairing(subscription: PushSubscriptionRecord) {
  const pairingId = randomUUID();
  const viewerToken = randomToken();
  let code: string | null = null;
  for (let attempt = 0; attempt < 8; attempt += 1) {
    const candidate = pairingCode();
    const reserved = await storeSet(`pairing-code:${candidate}`, pairingId, {
      expiresIn: PAIRING_TTL,
      onlyIfMissing: true,
    });
    if (reserved) {
      code = candidate;
      break;
    }
  }
  if (!code) throw new Error("Unable to reserve a pairing code");

  const record: PairingRecord = {
    subscription,
    createdAt: new Date().toISOString(),
    viewerTokenHash: tokenHash(viewerToken),
  };
  await Promise.all([
    storeSet(`pairing:${pairingId}`, encryptJSON(record), { expiresIn: PAIRING_TTL }),
    storeSet(`pairing-status:${pairingId}`, "pending", { expiresIn: PAIRING_TTL }),
  ]);

  return {
    code,
    pairingId,
    viewerToken,
    expiresAt: new Date(Date.now() + PAIRING_TTL * 1000).toISOString(),
  };
}

export async function completePairing(code: string) {
  const pairingId = await storeGet<string>(`pairing-code:${code}`);
  if (!pairingId) return null;
  const encrypted = await storeGet<string>(`pairing:${pairingId}`);
  if (!encrypted) return null;

  const record = decryptJSON<PairingRecord>(encrypted);
  const channelId = randomUUID().replaceAll("-", "");
  const token = randomToken();
  const channel: ChannelRecord = { ...record, tokenHash: tokenHash(token) };

  await storeSet(`channel:${channelId}`, encryptJSON(channel));
  await storeSet(`pairing-status:${pairingId}`, { status: "paired", channelId }, { expiresIn: 3600 });
  await storeDelete(`pairing-code:${code}`, `pairing:${pairingId}`);
  return { channelId, token };
}

export async function pairingStatus(pairingId: string) {
  const value = await storeGet<string | { status: string; channelId?: string }>(
    `pairing-status:${pairingId}`,
  );
  if (!value) return { status: "expired" };
  return typeof value === "string" ? { status: value } : value;
}

export async function pendingSubscription(pairingId: string) {
  const encrypted = await storeGet<string>(`pairing:${pairingId}`);
  return encrypted ? decryptJSON<PairingRecord>(encrypted).subscription : null;
}

export async function channelRecord(channelId: string) {
  const encrypted = await storeGet<string>(`channel:${channelId}`);
  return encrypted ? decryptJSON<ChannelRecord>(encrypted) : null;
}

export async function deleteChannel(channelId: string) {
  await storeDelete(`channel:${channelId}`);
}
