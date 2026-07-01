import { z } from "zod";

export const pushSubscriptionSchema = z.object({
  endpoint: z.string().url().max(2048),
  expirationTime: z.number().nullable().optional(),
  keys: z.object({
    p256dh: z.string().min(20).max(256),
    auth: z.string().min(8).max(128),
  }),
});

export const pairingStartSchema = z.object({
  subscription: pushSubscriptionSchema,
});

export const pairingCompleteSchema = z.object({
  code: z.string().trim().toUpperCase().regex(/^[A-HJ-NP-Z2-9]{8}$/),
});

export const pairingTestSchema = z.object({
  pairingId: z.string().uuid(),
});

export const notificationSchema = z.object({
  id: z.string().uuid(),
  projectName: z.string().min(1).max(100),
  eventType: z.enum(["permission_prompt", "idle_prompt", "unknown"]),
  message: z.string().min(1).max(240),
  timestamp: z.string().datetime(),
});

export type PushSubscriptionRecord = z.infer<typeof pushSubscriptionSchema>;
export type NotificationPayload = z.infer<typeof notificationSchema>;
export type ActiveAlert = NotificationPayload;
