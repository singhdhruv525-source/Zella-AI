// R12b (D-124): while a business is stopped for a failed plan payment, the database refuses members' writes with
// PAYMENT_REQUIRED. The CRM says what happened, that nothing was saved, and what to do (UX-10), never the code alone.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { authErrorIs } from "../src/authCodes.js";

const source = readFileSync(new URL("../src/BusinessShared.jsx", import.meta.url), "utf8");
const start = source.indexOf("const NEEDS_UPDATE");
const end = source.indexOf("return message;\n};", start) + "return message;\n};".length;
const context = vm.createContext({ authErrorIs });
vm.runInContext(`${source.slice(start, end).replaceAll("export ", "")}; this.friendly = friendly;`, context);

test("PAYMENT_REQUIRED reads as words: what happened, nothing saved, how to pay", () => {
  const words = context.friendly({ message: "PAYMENT_REQUIRED" });
  assert.equal(words, "The Zella Voice plan payment failed, so nothing can be added or changed until it is paid. Nothing was saved. The owner can pay on the Billing page.");
  assert.doesNotMatch(words, /PAYMENT_REQUIRED|[—–]/);
});

test("the database's code with surrounding spaces still reads as words", () => {
  assert.match(context.friendly({ message: " PAYMENT_REQUIRED " }), /^The Zella Voice plan payment failed/);
});
