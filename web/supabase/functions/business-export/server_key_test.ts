// The server key is compared in constant time (_shared/same_text.ts), never with === or !==, so the time an answer
// takes says nothing about how much of a guessed key was right.
import { assert } from "jsr:@std/assert@1";

Deno.test("the server key check uses sameText, not a plain comparison", () => {
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  assert(!/[!=]==\s*`Bearer \$\{server\}`/.test(src), "plain comparison of the server key");
  assert(/sameText\(req\.headers\.get\("authorization"\) \?\? "", `Bearer \$\{server\}`\)/.test(src), "sameText not used");
});
