// Owner, 12 Dec 2026: the CRM's "Money" page is called "Invoices & payments" (what it holds: estimates, invoices,
// deposits, fees and gift cards your team records). Only the words change; the page id, route and capability stay "money".
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const nav = readFileSync(new URL("../src/navigation/navConfig.js", import.meta.url), "utf8");
const money = readFileSync(new URL("../src/BusinessMoney.jsx", import.meta.url), "utf8");

test("the menu, page title and breadcrumb say Invoices & payments", () => {
  assert.match(nav, /\{ id: "money", group: "crm", order: 30, label: "Invoices & payments", icon: "payments", page: "money", capability: "money",/);
  assert.match(money, /<PageHead crumb="CRM \/ Invoices & payments" title="Invoices & payments"/);
  assert.match(money, /<Modal title="Add to Invoices & payments"/);
});

test("no CRM screen still calls the page Money", () => {
  assert.doesNotMatch(nav, /label: "Money"/);
  assert.doesNotMatch(money, /"CRM \/ Money"|title="Money"|"Add to Money"/);
});
