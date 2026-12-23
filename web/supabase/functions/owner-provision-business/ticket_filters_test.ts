import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { ticketListFilters } from "./index.ts";

// CodeAnt on #816 (4906374085): the business page's ticket panel reads one ticket, never all of a business's tickets
Deno.test("tickets_list filters: status, business and one ticket", () => {
  const B = "11111111-1111-4111-8111-111111111111", T = "22222222-2222-4222-8222-222222222222";
  assertEquals(ticketListFilters({}), []);
  assertEquals(ticketListFilters({ businessId: B }), [["business_id", B]]);
  assertEquals(ticketListFilters({ businessId: B, ticketId: T }), [["business_id", B], ["id", T]]);
  assertEquals(ticketListFilters({ status: "open" }), [["status", "open"]]);
  assertThrows(() => ticketListFilters({ ticketId: "not-an-id" }));
});
