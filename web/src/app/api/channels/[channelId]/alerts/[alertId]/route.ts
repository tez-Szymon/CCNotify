import { NextRequest, NextResponse } from "next/server";
import { resolveActiveAlert } from "@/lib/alerts";
import { tokensMatch } from "@/lib/crypto";
import { channelRecord } from "@/lib/pairing";
import { allowRequest } from "@/lib/rate-limit";
import { z } from "zod";

export const runtime = "nodejs";

export async function DELETE(
  request: NextRequest,
  context: { params: Promise<{ channelId: string; alertId: string }> },
) {
  const { channelId, alertId } = await context.params;
  if (!/^[a-f0-9]{32}$/.test(channelId) || !z.string().uuid().safeParse(alertId).success) {
    return NextResponse.json({ error: "Invalid alert." }, { status: 404 });
  }
  if (!(await allowRequest(`resolve:${channelId}`, 120, 60))) {
    return NextResponse.json({ error: "Too many requests." }, { status: 429 });
  }

  const token = request.headers.get("authorization")?.replace(/^Bearer /, "") ?? "";
  const channel = await channelRecord(channelId);
  if (!channel || !token || !tokensMatch(token, channel.tokenHash)) {
    return NextResponse.json({ error: "Unauthorized." }, { status: 401 });
  }

  await resolveActiveAlert(channelId, alertId);
  return NextResponse.json({ resolved: true });
}
