// Owner, 12 Dec 2026: the CRM's "Money" page is called "Invoices & payments" (what it holds: estimates, invoices,
// deposits, fees and gift cards your team records). Only the words change; the page id, route and capability stay "money".
// Owner, 22 Dec 2026 (D-352, the approved menu): the menu item is the short word "Money"; the page it opens keeps its name.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const nav = readFileSync(new URL("../src/navigation/navConfig.js", import.meta.url), "utf8");
const money = readFileSync(new URL("../src/BusinessMoney.jsx", import.meta.url), "utf8");

test("the page title, its search name and breadcrumb say Invoices & payments; the menu item says Money", () => {
  assert.match(nav, /\{ id: "money", label: "Invoices & payments", icon: "payments", page: "money", capability: "money", capabilityRequired: true, roles: WORK_ROLES \}/);
  assert.match(nav, /\{ id: "money", group: "business", label: "Money", icon: "payments", pages: \[/);
  assert.match(money, /<PageHead crumb="CRM \/ Invoices & payments" title="Invoices & payments"/);
  assert.match(money, /<Modal title="Add to Invoices & payments"/);
});

test("the page itself never calls itself Money", () => {
  assert.doesNotMatch(money, /"CRM \/ Money"|title="Money"|"Add to Money"/);
});
