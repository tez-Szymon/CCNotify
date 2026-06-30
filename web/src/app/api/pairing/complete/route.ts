import { NextRequest, NextResponse } from "next/server";
import { completePairing } from "@/lib/pairing";
import { allowRequest, requestIP } from "@/lib/rate-limit";
import { pairingCompleteSchema } from "@/lib/schemas";

export const runtime = "nodejs";

export async function POST(request: NextRequest) {
  if (!(await allowRequest(`pair-complete:${requestIP(request)}`, 20, 600))) {
    return NextResponse.json({ error: "Too many pairing attempts." }, { status: 429 });
  }
  const parsed = pairingCompleteSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) {
    return NextResponse.json({ error: "Enter a valid eight-character code." }, { status: 400 });
  }
  const result = await completePairing(parsed.data.code);
  if (!result) {
    return NextResponse.json({ error: "The pairing code is invalid or expired." }, { status: 404 });
  }
  return NextResponse.json(result, { headers: { "cache-control": "no-store" } });
}
