import { assertEquals } from "jsr:@std/assert@1";
import { errorTag } from "./error_tag.ts";

// PRV-7, BE-7: a log line names what failed by its stable fields only, never by message text that can quote row values
Deno.test("a database error is logged by its code, never its message or details", () => {
  const e = { code: "23505", message: "duplicate key value violates unique constraint", details: "Key (email)=(owner@example.com) already exists.", hint: null };
  assertEquals(errorTag(e), "code=23505");
});
Deno.test("an Auth error is logged by its name and status", () => {
  const e = Object.assign(new Error("User owner@example.com already registered"), { name: "AuthApiError", status: 422, code: "email_exists" });
  assertEquals(errorTag(e), "code=email_exists name=AuthApiError status=422");
});
Deno.test("a thrown error is logged by its name only", () => {
  assertEquals(errorTag(new TypeError("Cannot read properties of null (reading '+15555550100')")), "name=TypeError");
  assertEquals(errorTag(new DOMException("timed out", "TimeoutError")), "name=TimeoutError");
});
Deno.test("anything else, or fields that don't look like codes, log as unknown", () => {
  for (const e of [null, undefined, "owner@example.com", 42, {}, { code: "Key (email)=(owner@example.com)" }, { name: "x".repeat(80) }, { status: "500" }]) assertEquals(errorTag(e), "unknown", JSON.stringify(e));
});
