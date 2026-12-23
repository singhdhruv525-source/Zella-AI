// The CRM page for the estimates, invoices, deposits, fees and gift cards your team records. It was "Invoices & payments"
// (owner, 12 Dec 2026); since the approved six group menu (owner, 22 Dec 2026, D-352) the menu, the page title and the
// breadcrumb all say Money. The page id, route and capability stay "money".
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const nav = readFileSync(new URL("../src/navigation/navConfig.js", import.meta.url), "utf8");
const money = readFileSync(new URL("../src/BusinessMoney.jsx", import.meta.url), "utf8");

test("the menu, page title, breadcrumb and pop up all say Money", () => {
  assert.match(nav, /\{ id: "money", group: "business", label: "Money", icon: "payments", pages: \[/);
  assert.match(nav, /\{ id: "money", label: "Money", icon: "payments", page: "money", capability: "money", capabilityRequired: true, roles: WORK_ROLES \}/);
  assert.match(money, /<PageHead crumb="Business \/ Money" title="Money"/);
  assert.match(money, /<Modal title="Add to Money"/);
});

test("the old name is gone from the menu and the page", () => {
  for (const src of [nav, money]) assert.doesNotMatch(src, /Invoices & payments/);
});
