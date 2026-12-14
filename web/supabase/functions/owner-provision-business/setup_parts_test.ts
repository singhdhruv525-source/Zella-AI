// Create Business step 3 in parts (D-302): the Phone number part saves without the spam settings; Connections saves
// with them. No part sent is an older screen, which saves as before; a part that is sent but isn't one of the two is
// refused, never saved as a save with no part (CodeAnt 4921287773, 4921294370).
import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { integrationsPart, textsCustomers } from "./setup_parts.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const bad = (m: string) => new InputError(m);

Deno.test("the part is phone or connections, or none when not sent", () => {
  assertEquals(integrationsPart({ part: "phone" }, bad), "phone");
  assertEquals(integrationsPart({ part: "connections" }, bad), "connections");
  assertEquals(integrationsPart({}, bad), null);
});

Deno.test("a part that is sent but isn't phone or connections is refused", () => {
  for (const part of ["texting", 3, "", null, true, ["phone"]]) {
    const e = assertThrows(() => integrationsPart({ part }, bad), InputError);
    assertEquals(e.status, 400);
  }
});

// CodeAnt 4921294384: a yes or no that is sent but isn't a yes or no is refused, never replaced by the industry's default
Deno.test("whether the business texts its customers goes to the database only as a yes or no", () => {
  assertEquals(textsCustomers({ textsCustomers: true }, bad), { texts_customers: true });
  assertEquals(textsCustomers({ textsCustomers: false }, bad), { texts_customers: false });
  assertEquals(textsCustomers({}, bad), {});
  for (const v of ["yes", 1, null, "true"]) {
    const e = assertThrows(() => textsCustomers({ textsCustomers: v }, bad), InputError);
    assertEquals(e.status, 400);
  }
});
