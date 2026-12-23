// Zella Voice: D-273 (owner, 9 Dec 2026, "Same number cant use"). The Phone step refuses a fallback number that is a
// Zella Voice number of any business (the numbers table is read whatever the business's or the number's state), with
// plain words and a 409; another number, or none, goes on to the save.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { FALLBACK_IS_ZELLA_VOICE, refuseZellaVoiceFallback } from "./index.ts";

function fake(rows: unknown[], error: unknown = null) {
  const asked: unknown[] = [];
  const admin = {
    from(table: string) {
      asked.push(table);
      const q = { select: () => q, eq: (col: string, v: unknown) => (asked.push([col, v]), q), limit: () => Promise.resolve({ data: rows, error }) };
      return q;
    },
  };
  return { admin: admin as never, asked };
}

Deno.test("a Zella Voice number (any business, any state) is refused with words, 409", async () => {
  const { admin, asked } = fake([{ id: "n1" }]);
  const e = await assertRejects(() => refuseZellaVoiceFallback(admin, "+15125550887")) as Error & { status?: number };
  assertEquals([e.message, e.status], [FALLBACK_IS_ZELLA_VOICE, 409]);
  assertEquals(asked, ["business_phone_numbers", ["e164", "+15125550887"]]);
});

Deno.test("another number, or none, is not refused", async () => {
  await refuseZellaVoiceFallback(fake([]).admin, "+15125550996");
  const none = fake([{ id: "n1" }]);
  await refuseZellaVoiceFallback(none.admin, "");
  assertEquals(none.asked, []);
});

Deno.test("a failed read is not taken as allowed", async () => {
  await assertRejects(() => refuseZellaVoiceFallback(fake([], { message: "boom" }).admin, "+15125550887"));
});
