import { NextRequest, NextResponse } from "next/server";
import { activeAlerts } from "@/lib/alerts";
import { tokensMatch } from "@/lib/crypto";
import { channelRecord } from "@/lib/pairing";
import { allowRequest } from "@/lib/rate-limit";

export const runtime = "nodejs";

export async function GET(
  request: NextRequest,
  context: { params: Promise<{ channelId: string }> },
) {
  const { channelId } = await context.params;
  if (!/^[a-f0-9]{32}$/.test(channelId)) {
    return NextResponse.json({ error: "Invalid channel." }, { status: 404 });
  }
  if (!(await allowRequest(`alerts:${channelId}`, 120, 60))) {
    return NextResponse.json({ error: "Too many requests." }, { status: 429 });
  }

  const token = request.headers.get("authorization")?.replace(/^Bearer /, "") ?? "";
  const channel = await channelRecord(channelId);
  if (!channel?.viewerTokenHash || !token || !tokensMatch(token, channel.viewerTokenHash)) {
    return NextResponse.json({ error: "Unauthorized." }, { status: 401 });
  }

  return NextResponse.json(
    { alerts: await activeAlerts(channelId) },
    { headers: { "cache-control": "no-store" } },
  );
}
