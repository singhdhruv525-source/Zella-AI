// One paging rule for every page read (documents, plans, offers, business pricing, offer claims, approvals): page a
// whole number from 0, at most 100,000; size one of the allowed sizes, else 25.
import { assertEquals } from "jsr:@std/assert@1";
import { DOCUMENT_PAGE_SIZES, PLANS_PAGE_SIZES, pageAndSize } from "./platform.ts";

Deno.test("paging: page from 0 (whole, capped at 100,000), size from the allowed list or 25", () => {
  assertEquals(pageAndSize({}, PLANS_PAGE_SIZES), { page: 0, size: 25 });
  assertEquals(pageAndSize({ page: 3.7, size: 50 }, PLANS_PAGE_SIZES), { page: 3, size: 50 });
  assertEquals(pageAndSize({ page: -2, size: 7 }, PLANS_PAGE_SIZES), { page: 0, size: 25 });
  assertEquals(pageAndSize({ page: "x", size: "100" }, DOCUMENT_PAGE_SIZES), { page: 0, size: 100 });
  assertEquals(pageAndSize({ page: 9_999_999, size: 100 }, PLANS_PAGE_SIZES), { page: 100_000, size: 100 });
  assertEquals(pageAndSize({ page: Infinity }, PLANS_PAGE_SIZES), { page: 0, size: 25 });
});

Deno.test("paging: the four page reads use the one helper", () => {
  const src = Deno.readTextFileSync(new URL("./platform.ts", import.meta.url));
  assertEquals((src.match(/Math\.min\(page, 100_000\)/g) ?? []).length, 1);
  assertEquals((src.match(/pageAndSize\(fields, /g) ?? []).length, 4);
});
