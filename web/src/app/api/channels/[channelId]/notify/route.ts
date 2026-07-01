import { NextRequest, NextResponse } from "next/server";
import { channelRecord, deleteChannel } from "@/lib/pairing";
import { allowRequest } from "@/lib/rate-limit";
import { notificationSchema } from "@/lib/schemas";
import { tokensMatch } from "@/lib/crypto";
import { sendPush } from "@/lib/web-push";
import { addActiveAlert, deleteActiveAlerts } from "@/lib/alerts";

export const runtime = "nodejs";

export async function POST(
  request: NextRequest,
  context: { params: Promise<{ channelId: string }> },
) {
  const { channelId } = await context.params;
  if (!/^[a-f0-9]{32}$/.test(channelId)) {
    return NextResponse.json({ error: "Invalid channel." }, { status: 404 });
  }
  if (!(await allowRequest(`notify:${channelId}`, 30, 60))) {
    return NextResponse.json({ error: "Notification rate limit exceeded." }, { status: 429 });
  }

  const authorization = request.headers.get("authorization");
  const token = authorization?.startsWith("Bearer ") ? authorization.slice(7) : "";
  const channel = await channelRecord(channelId);
  if (!channel || !token || !tokensMatch(token, channel.tokenHash)) {
    return NextResponse.json({ error: "Unauthorized." }, { status: 401 });
  }

  const parsed = notificationSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) {
    return NextResponse.json({ error: "Invalid notification payload." }, { status: 400 });
  }

  try {
    const active = await addActiveAlert(channelId, parsed.data);
    if (!active) return NextResponse.json({ sent: false, resolved: true });
    await sendPush(channel.subscription, parsed.data);
    return NextResponse.json({ sent: true });
  } catch (error) {
    const statusCode =
      typeof error === "object" && error && "statusCode" in error
        ? Number(error.statusCode)
        : 500;
    if (statusCode === 404 || statusCode === 410) {
      await deleteActiveAlerts(channelId);
      await deleteChannel(channelId);
      return NextResponse.json({ error: "The iPhone subscription has expired." }, { status: 410 });
    }
    throw error;
  }
}
