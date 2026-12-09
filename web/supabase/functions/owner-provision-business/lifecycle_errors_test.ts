// Zella Voice: the business lifecycle's database refusals as the admin reads them (owner-provision-business index.ts).
// Reviewer P2 on #681 (9 Dec 2026): reactivating a live business without a valid fallback number is refused by the
// database (FALLBACK_NUMBER_REQUIRED, sql/zella_fallback_number_required.sql); the admin gets a 409 with plain words and
// the code passed through, never a generic failure.
import { assertEquals } from "jsr:@std/assert@1";
import { lifecycleError } from "./index.ts";

Deno.test("reactivating without a valid fallback number: 409, the admin's words, the code passed through", () => {
  const e = lifecycleError({ message: "FALLBACK_NUMBER_REQUIRED" }) as Error & { status?: number; code?: string };
  assertEquals(e.message, "This business needs a valid fallback number before it can be reactivated. Set one on its Phone tab, then reactivate.");
  assertEquals(e.status, 409);
  assertEquals(e.code, "FALLBACK_NUMBER_REQUIRED");
});

Deno.test("the other lifecycle refusals keep their words", () => {
  const e = lifecycleError({ message: "NOT_SUSPENDED" }) as Error & { status?: number };
  assertEquals([e.message, e.status], ["This business isn't suspended", 409]);
});
