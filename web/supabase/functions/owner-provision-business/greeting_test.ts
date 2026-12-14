// Step 4's preview shows the greeting the call path builds (zella_call_greeting), never a copy kept in the screen
// (CodeAnt 4920301762 on #831): the saved greeting goes in, the database's answer comes out, a failure is null.
import { assertEquals } from "jsr:@std/assert@1";
import { callerGreeting } from "./greeting.ts";

const client = (answer: { data?: unknown; error?: unknown }, calls: unknown[] = []) =>
  ({ rpc: (fn: string, args: unknown) => { calls.push([fn, args]); return Promise.resolve(answer); } }) as never;
const B = "00000000-0000-4000-8000-000000000001";

Deno.test("asks the database for the greeting callers hear, with the saved greeting", async () => {
  const calls: unknown[] = [];
  const out = await callerGreeting(client({ data: "Thank you for calling Example. This is the AI receptionist. How may I assist you today?" }, calls), B, "  ");
  assertEquals(calls, [["zella_call_greeting", { p_business_id: B, p_greeting: null }]]);
  assertEquals(out, "Thank you for calling Example. This is the AI receptionist. How may I assist you today?");
});

Deno.test("passes a saved greeting as it is", async () => {
  const calls: unknown[] = [];
  await callerGreeting(client({ data: "Hi" }, calls), B, "Hello from {name}");
  assertEquals(calls, [["zella_call_greeting", { p_business_id: B, p_greeting: "Hello from {name}" }]]);
});

Deno.test("a database error or an empty answer is null, so the screen says it can't be shown", async () => {
  assertEquals(await callerGreeting(client({ error: { message: "x" } }), B, ""), null);
  assertEquals(await callerGreeting(client({ data: "" }), B, ""), null);
  const throwing = { rpc: () => Promise.reject(new Error("down")) } as never;
  assertEquals(await callerGreeting(throwing, B, ""), null);
});
