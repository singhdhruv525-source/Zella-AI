// The menu item that was "Invoices & payments" (until 12 Dec 2026) and then "Money" (D-352) is Billing since D-379 (owner, 24 Dec 2026: "why we need money everything can go
// under billing"; design approved 25 Dec 2026). Its second page keeps the id, route and capability "money", so saved links and notices still open it.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const nav = readFileSync(new URL("../src/navigation/navConfig.js", import.meta.url), "utf8");
const hub = readFileSync(new URL("../src/billing/crm/BillingHub.jsx", import.meta.url), "utf8");

test("the menu says Billing, with the owner's page first and customer payments on the old address", () => {
  assert.match(nav, /\{ id: "money", group: "business", label: "Billing", icon: "receipt_long", ownTabs: true, pages: \[/);
  assert.match(nav, /\{ id: "billing", label: "Billing", icon: "receipt_long", page: "billing", roles: \["owner"\] \}/);
  assert.match(nav, /\{ id: "money", label: "Customer payments", icon: "payments", page: "money", capability: "money", capabilityRequired: true, roles: WORK_ROLES \}/);
  assert.match(hub, /"Billing" : "Customer payments"/);
});

test("the old names are gone from the menu", () => {
  assert.doesNotMatch(nav, /Invoices & payments/); assert.doesNotMatch(nav, /label: "Money"/);
});
