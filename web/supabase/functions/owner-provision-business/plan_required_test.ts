// sql/zella_plan_limits_closed.sql: a business with no saved plan and no subscription is refused PLAN_REQUIRED when a
// number is assigned or switched on. The admin sees why, in words, with 409, never a raw database error. Fake values.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PLAN_REQUIRED_WORDS, settingsHandlers, type Kit } from "./settings.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const k = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v: unknown) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v: unknown, label = "business") => {
    const id = typeof v === "string" ? v.trim() : "";
    if (!UUID_RE.test(id)) throw new InputError(`A valid ${label} is required`);
    return id;
  },
  validTimezone: () => true, InputError, EMAIL_RE: /@/, UUID_RE,
} as unknown as Kit;
const BIZ = "3f000000-0000-0000-0000-00000000b000";
const NUM = "3f000000-0000-0000-0000-00000000a000";

// every write answers the database's refusal; a read answers the number's row
function db() {
  const refusal = { data: null, error: { message: "PLAN_REQUIRED" } };
  const chain: Record<string, unknown> = {};
  for (const m of ["select", "eq", "insert", "update", "order", "limit"]) chain[m] = () => chain;
  chain.single = async () => refusal;
  chain.maybeSingle = async () => ({ data: { business_id: BIZ, e164: "+15555550100", status: "paused" }, error: null });
  chain.then = (ok: (v: unknown) => unknown) => Promise.resolve(refusal).then(ok);
  return { from: () => chain } as unknown as SupabaseClient;
}
const ctx = { userId: "user", role: "zella_owner", aal: "aal2", mfa: true };

Deno.test("assigning a number to a business with no saved plan says to save the plan first", async () => {
  const h = settingsHandlers(db(), { businessId: BIZ, e164: "+15555550100" }, ctx, k).handlers;
  const e = await assertRejects(() => h.number_assign(), InputError) as InputError;
  assertEquals([e.message, e.status], [PLAN_REQUIRED_WORDS, 409]);
});

Deno.test("switching a number on for a business with no saved plan says the same", async () => {
  const h = settingsHandlers(db(), { id: NUM, status: "active", reason: "Fake reason" }, ctx, k).handlers;
  const e = await assertRejects(() => h.number_set_status(), InputError) as InputError;
  assertEquals([e.message, e.status], [PLAN_REQUIRED_WORDS, 409]);
});
