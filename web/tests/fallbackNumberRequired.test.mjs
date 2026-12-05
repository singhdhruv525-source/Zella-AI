// D-131: the database refuses FALLBACK_NUMBER_REQUIRED when the owner is invited, a business goes live, or a live
// business's fallback number is cleared. Admin screens say what happened, that nothing was saved, and what to do (UX-10).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../src/admin/adminOps.jsx", import.meta.url), "utf8");
const start = source.indexOf("const ERRORS = {");
const end = source.indexOf("export async function rpc(");
const context = vm.createContext({});
vm.runInContext(`${source.slice(start, end).replaceAll("export ", "")}; this.friendlyError = friendlyError;`, context);

test("FALLBACK_NUMBER_REQUIRED reads as words, never the code", () => {
  const words = context.friendlyError({ message: "FALLBACK_NUMBER_REQUIRED" });
  assert.equal(words, "This business needs a valid fallback number: the owner can't be invited and the business can't go live without one, and a live business's number can be replaced but not removed. Nothing was saved.");
  assert.doesNotMatch(words, /FALLBACK_NUMBER_REQUIRED|[—–]/);
});
