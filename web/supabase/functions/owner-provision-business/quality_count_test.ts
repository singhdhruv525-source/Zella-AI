// Overview's data quality rows: a count that couldn't be read is null (the screen says "Not available"), never 0
// (UX-1; owner, 25 Dec 2026). Pure: no network, no database.
// deno test --no-lock -A web/supabase/functions/owner-provision-business/quality_count_test.ts
import { assertEquals } from "jsr:@std/assert@1";
import { qualityCount } from "./settings.ts";

Deno.test("a read count is the number, zero included", () => {
  assertEquals(qualityCount({ count: 0, error: null }), 0);
  assertEquals(qualityCount({ count: 7, error: null }), 7);
});

Deno.test("a failed or missing count is null, never 0", () => {
  assertEquals(qualityCount({ count: null, error: { message: "permission denied" } }), null);
  assertEquals(qualityCount({ count: 3, error: { message: "timeout" } }), null);
  assertEquals(qualityCount({ count: null, error: null }), null);
});
