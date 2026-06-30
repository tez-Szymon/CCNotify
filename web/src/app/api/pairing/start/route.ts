import { NextRequest, NextResponse } from "next/server";
import { startPairing } from "@/lib/pairing";
import { allowRequest, requestIP } from "@/lib/rate-limit";
import { pairingStartSchema } from "@/lib/schemas";

export const runtime = "nodejs";

export async function POST(request: NextRequest) {
  if (!(await allowRequest(`pair-start:${requestIP(request)}`, 8, 600))) {
    return NextResponse.json({ error: "Too many pairing attempts." }, { status: 429 });
  }
  const parsed = pairingStartSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) {
    return NextResponse.json({ error: "Invalid push subscription." }, { status: 400 });
  }
  const result = await startPairing(parsed.data.subscription);
  return NextResponse.json(result, { headers: { "cache-control": "no-store" } });
}
