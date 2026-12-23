// signup-check: the bot check rules (logic.ts). The shaping of the price list is covered in handle_test.ts.
import { assertEquals } from "jsr:@std/assert@1";
import { allowedHostnames, captchaPassed } from "./logic.ts";

Deno.test("allowed addresses: exact hostnames only; anything else is left out", () => {
  assertEquals(allowedHostnames(" App.Example.com, crm.example.com ,"), ["app.example.com", "crm.example.com"]);
  assertEquals(allowedHostnames("*.example.com,https://app.example.com,localhost,127.0.0.1,app.example.com:443,app.example.com/x,*"), []);
  assertEquals(allowedHostnames(undefined), []);
});
Deno.test("a bot check passes only when solved, on our address, for this action", () => {
  const good = { success: true, hostname: "app.example.com", action: "signup_email" };
  assertEquals(captchaPassed(good, ["app.example.com"]), true);
  for (const v of [null, "yes", { ...good, success: "true" }, { ...good, hostname: "evil.example" }, { ...good, action: "login" }]) assertEquals(captchaPassed(v, ["app.example.com"]), false);
  assertEquals(captchaPassed(good, []), false);
});
