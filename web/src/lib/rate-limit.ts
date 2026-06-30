import { incrementWithExpiry } from "@/lib/store";
import type { NextRequest } from "next/server";

export function requestIP(request: NextRequest) {
  return request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "unknown";
}

export async function allowRequest(key: string, limit: number, windowSeconds: number) {
  const count = await incrementWithExpiry(`rate:${key}`, windowSeconds);
  return count <= limit;
}
