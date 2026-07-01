import webPush from "web-push";
import type { NotificationPayload, PushSubscriptionRecord } from "@/lib/schemas";

let configured = false;

function configure() {
  if (configured) return;
  const publicKey = process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
  const privateKey = process.env.VAPID_PRIVATE_KEY;
  const subject = process.env.VAPID_SUBJECT;
  if (!publicKey || !privateKey || !subject) {
    throw new Error("VAPID keys are not configured");
  }
  webPush.setVapidDetails(subject, publicKey, privateKey);
  configured = true;
}

export async function sendPush(
  subscription: PushSubscriptionRecord,
  payload: NotificationPayload | null,
) {
  configure();
  const notification = payload
    ? {
        title:
          payload.eventType === "permission_prompt"
            ? "Claude needs permission"
            : "Claude is waiting for you",
        body: `${payload.projectName} — ${payload.message}`,
        tag: `ccnotify-${payload.id}`,
        alertId: payload.id,
        url: "/",
      }
    : {
        title: "CCNotify is ready",
        body: "Push notifications are working on this iPhone.",
        tag: "ccnotify-test",
        url: "/",
      };

  return webPush.sendNotification(subscription, JSON.stringify(notification), {
    TTL: 300,
    urgency: "high",
  });
}
