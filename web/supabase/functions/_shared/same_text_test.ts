import { assert, assertEquals } from "jsr:@std/assert@1";
import { sameText } from "./same_text.ts";

Deno.test("sameText: equal only when every byte and the length match", () => {
  assert(sameText("Bearer test-secret", "Bearer test-secret"));
  assert(sameText("", ""));
  for (const [a, b] of [["Bearer test-secret", "Bearer test-secreT"], ["Bearer test-secret", "Bearer test-secret "], ["", "x"], ["é", "e"], ["Bearer test-secret", "Bearer test"]]) {
    assertEquals(sameText(a, b), false, `${a} vs ${b}`);
  }
});
