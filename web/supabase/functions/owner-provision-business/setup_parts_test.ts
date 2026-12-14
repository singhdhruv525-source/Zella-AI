// Create Business step 3 in parts (D-302): the Phone number part saves without the spam settings; Connections saves
// with them. Anything else sent as the part is no part, so an older screen saves as before.
import { assertEquals } from "jsr:@std/assert@1";
import { integrationsPart, textsCustomers } from "./setup_parts.ts";

Deno.test("the part is phone or connections, or none", () => {
  assertEquals(integrationsPart({ part: "phone" }), "phone");
  assertEquals(integrationsPart({ part: "connections" }), "connections");
  assertEquals(integrationsPart({ part: "texting" }), null);
  assertEquals(integrationsPart({}), null);
  assertEquals(integrationsPart({ part: 3 }), null);
});

Deno.test("whether the business texts its customers goes to the database only as a yes or no", () => {
  assertEquals(textsCustomers({ textsCustomers: true }), { texts_customers: true });
  assertEquals(textsCustomers({ textsCustomers: false }), { texts_customers: false });
  assertEquals(textsCustomers({ textsCustomers: "yes" }), {});
  assertEquals(textsCustomers({}), {});
});
