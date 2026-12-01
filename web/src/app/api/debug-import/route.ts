import { NextResponse } from "next/server";
export const runtime = "nodejs";
export async function GET() {
  try {
    const m = await import("@/lib/firebase/admin");
    return NextResponse.json({ ok: true, keys: Object.keys(m) });
  } catch (e: any) {
    return NextResponse.json({ ok: false, message: e?.message, stack: e?.stack, name: e?.name }, { status: 500 });
  }
}
