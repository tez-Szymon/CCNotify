import { NextResponse } from "next/server";

export const dynamic = "force-dynamic";

export function GET() {
  const vapidPublicKey = process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
  if (!vapidPublicKey) {
    return NextResponse.json({ error: "Push notifications are not configured." }, { status: 503 });
  }
  return NextResponse.json(
    { vapidPublicKey },
    { headers: { "cache-control": "no-store" } },
  );
}
