// CodeAnt on #865 (4992273286): after the draft was saved, a refusal of the next step never says nothing was changed
import { test } from "node:test";
import assert from "node:assert/strict";
import { refusalWords } from "../src/admin/plansKit/refusalWords.js";

test("a refusal says nothing changed only when nothing did", () => {
  assert.equal(refusalWords({ code: "SECOND_PERSON_NEEDED" }), "Another owner has to approve it: nobody approves their own offer. Nothing was changed.");
  const after = refusalWords({ code: "SECOND_PERSON_NEEDED" }, { changed: true });
  assert.equal(after, "Another owner has to approve it: nobody approves their own offer.");
  assert.doesNotMatch(refusalWords({ message: "Timeout." }, { changed: true }), /Nothing was changed/);
  assert.equal(refusalWords({ message: "Timeout." }), "Timeout. Nothing was changed.");
});
