import { NextRequest, NextResponse } from "next/server";
import { pendingSubscription } from "@/lib/pairing";
import { allowRequest, requestIP } from "@/lib/rate-limit";
import { pairingTestSchema } from "@/lib/schemas";
import { sendPush } from "@/lib/web-push";

export const runtime = "nodejs";

export async function POST(request: NextRequest) {
  if (!(await allowRequest(`pair-test:${requestIP(request)}`, 5, 600))) {
    return NextResponse.json({ error: "Too many test notifications." }, { status: 429 });
  }
  const parsed = pairingTestSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ error: "Invalid pairing session." }, { status: 400 });
  const subscription = await pendingSubscription(parsed.data.pairingId);
  if (!subscription) return NextResponse.json({ error: "This pairing session has expired." }, { status: 404 });
  await sendPush(subscription, null);
  return NextResponse.json({ sent: true });
}
