import { decryptJSON, encryptJSON } from "@/lib/crypto";
import type { ActiveAlert } from "@/lib/schemas";
import { storeDelete, storeGet, storeSet } from "@/lib/store";

const ALERT_TTL_SECONDS = 24 * 60 * 60;

function alertsKey(channelId: string) {
  return `channel-alerts:${channelId}`;
}

function resolvedKey(channelId: string, alertId: string) {
  return `resolved-alert:${channelId}:${alertId}`;
}

export async function activeAlerts(channelId: string): Promise<ActiveAlert[]> {
  const encrypted = await storeGet<string>(alertsKey(channelId));
  if (!encrypted) return [];
  return decryptJSON<ActiveAlert[]>(encrypted)
    .filter((alert) => Date.now() - new Date(alert.timestamp).getTime() < ALERT_TTL_SECONDS * 1000)
    .sort((a, b) => b.timestamp.localeCompare(a.timestamp));
}

export async function addActiveAlert(channelId: string, alert: ActiveAlert) {
  if (await storeGet(resolvedKey(channelId, alert.id))) return false;
  const alerts = await activeAlerts(channelId);
  const updated = [alert, ...alerts.filter((existing) => existing.id !== alert.id)].slice(0, 50);
  await storeSet(alertsKey(channelId), encryptJSON(updated), { expiresIn: ALERT_TTL_SECONDS });
  return true;
}

export async function resolveActiveAlert(channelId: string, alertId: string) {
  await storeSet(resolvedKey(channelId, alertId), true, { expiresIn: ALERT_TTL_SECONDS });
  const alerts = await activeAlerts(channelId);
  const updated = alerts.filter((alert) => alert.id !== alertId);
  if (updated.length === 0) {
    await storeDelete(alertsKey(channelId));
  } else {
    await storeSet(alertsKey(channelId), encryptJSON(updated), { expiresIn: ALERT_TTL_SECONDS });
  }
}

export async function deleteActiveAlerts(channelId: string) {
  await storeDelete(alertsKey(channelId));
}
