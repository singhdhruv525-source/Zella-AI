// Which plans get the web CRM (owner, 10 Dec 2026, D-278): Nova, Apex and Custom get the web CRM and the app; Core is app only.
import test from "node:test";
import assert from "node:assert/strict";
import { hasWebCrm, webCrmLine } from "../src/lib/tiers.js";
import { compareRows } from "../src/plan/planModel.js";

test("only Core is app only", () => {
  assert.equal(hasWebCrm("core"), false);
  for (const t of ["nova", "apex", "custom"]) assert.equal(hasWebCrm(t), true, t);
  assert.equal(hasWebCrm("pro"), false);
  assert.equal(hasWebCrm(""), false);
});

test("the card line says it in words, with a tick or a cross", () => {
  assert.deepEqual(webCrmLine("core"), { icon: "close", tone: "no", text: "App only, no web CRM" });
  assert.deepEqual(webCrmLine("nova"), { icon: "check", tone: "yes", text: "Web CRM and app" });
  assert.deepEqual(webCrmLine("custom"), { icon: "check", tone: "yes", text: "Web CRM and app" });
});

test("compare plans has a Web CRM row, even when the price list sets nothing else", () => {
  const c = compareRows({ currency: "USD", plans: {} }, "monthly");
  assert.deepEqual(c.rows.find((r) => r.label === "Web CRM").cells, ["Not included", "Included", "Included", "Included"]);
});
