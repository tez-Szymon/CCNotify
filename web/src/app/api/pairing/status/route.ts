import { NextRequest, NextResponse } from "next/server";
import { pairingStatus } from "@/lib/pairing";
import { z } from "zod";

export const runtime = "nodejs";

export async function GET(request: NextRequest) {
  const id = z.string().uuid().safeParse(request.nextUrl.searchParams.get("id"));
  if (!id.success) return NextResponse.json({ error: "Invalid pairing session." }, { status: 400 });
  return NextResponse.json(
    { status: await pairingStatus(id.data) },
    { headers: { "cache-control": "no-store" } },
  );
}
