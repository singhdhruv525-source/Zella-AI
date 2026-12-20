// Settings pages that repeated a menu page: removed, and their old addresses forward (settings/moved.js).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { MOVED, movedTo } from "../src/settings/moved.js";

const settings = readFileSync(new URL("../src/SettingsPage.jsx", import.meta.url), "utf8");

test("old addresses forward to the page that has them now", () => {
  assert.equal(movedTo("tenants", "all"), "/businesses");
  assert.equal(movedTo("users", "admins"), "/users");
  assert.equal(movedTo("billing", "invoices"), "/plans");
  assert.equal(movedTo("ai", "registry"), "/ai-phone/receptionists");
  assert.equal(movedTo("offers"), "/offers");
  assert.equal(movedTo("offers", "rules"), "/offers");
  assert.equal(movedTo("support", "logs"), "/operations");
});

test("AI and phone: one area (AP1); the provider keys show on Settings, System", () => {
  assert.equal(movedTo("ai", "providers"), "/ai-phone/receptionists");
  assert.equal(movedTo("ai", "testing"), "/ai-phone/quality");
  assert.equal(movedTo("ai", "keys"), "/settings/system");
  assert.equal(movedTo("ai", null), "/ai-phone");
  assert.equal(movedTo("voice", "numbers"), "/ai-phone/numbers");
  assert.equal(movedTo("voice", "costs"), "/ai-phone/providers");
  assert.equal(movedTo("voice", null), "/ai-phone");
  assert.equal(movedTo("voice", "anything"), "/ai-phone");
});

// Settings keeps only what is platform wide, in six sections (owner, 20 Dec 2026)
test("every older Settings page opens its new home", () => {
  for (const [s, p, to] of [
    ["general", "profile", "/settings"], ["general", "maintenance", "/settings"], ["general", "operations", "/settings/rules"], ["general", null, "/settings"],
    ["tenants", "onboarding", "/businesses"], ["tenants", "provisioning", "/businesses"], ["tenants", "data", "/settings/data"],
    ["users", "roles", "/users"], ["users", "permissions", "/users"], ["users", "auth", "/users"],
    ["plans", "entitlements", "/plans"], ["plans", "promotions", "/offers"], ["billing", "config", "/plans"], ["billing", "calling-usage", "/plans"],
    ["comms", "sms", "/messaging/sms"], ["comms", "templates", "/messaging/templates"], ["comms", "delivery", "/messaging"],
    ["integrations", "registry", "/integrations"], ["integrations", "n8n", "/automations"], ["integrations", "oauth", "/settings/system"], ["integrations", "webhooks", "/settings/system"],
    ["security", "retention", "/settings/data"], ["security", "privacy", "/settings/data"], ["security", "audit", "/audit-logs"], ["security", "secrets", "/settings/system"],
    ["alerts", "rules", "/settings/rules"], ["alerts", "history", "/operations"],
    ["analytics", "global", "/"], ["analytics", "quality", "/"], ["analytics", "reporting", "/settings/rules"],
    ["legal", "documents", "/settings/legal"], ["legal", "versions", "/settings/legal"], ["legal", "policy", "/settings/legal"],
    ["developer", "api", "/settings/system"], ["developer", "system", "/settings/system"],
    ["profile", "me", "/settings/account"], ["profile", "security", "/settings/account"], ["profile", null, "/settings/account"],
  ]) assert.equal(movedTo(s, p), to, `${s}/${p}`);
});

test("the six sections are not forwarded, so nothing loops", () => {
  for (const [s, p] of [["rules", null], ["data", null], ["legal", null], ["system", null], ["account", null], ["platform", null], [null, null]]) {
    assert.equal(movedTo(s, p), null, `${s}/${p}`);
  }
  // each destination inside Settings is a section that stays
  for (const to of Object.values(MOVED).filter((t) => t.startsWith("/settings"))) {
    const [, , section] = to.split("/");
    assert.equal(movedTo(section ?? null, null), null, to);
  }
});

test("names of Object properties are not destinations", () => {
  for (const [s, p] of [["constructor", null], ["toString", null], ["__proto__", null], ["hasOwnProperty", "x"]]) {
    assert.equal(movedTo(s, p), null, `${s}/${p}`);
  }
});

test("Settings forwards an older address before it loads, and needs you links open Data and privacy", () => {
  assert.match(settings, /const moved = movedTo\(section, sub\);/);
  assert.match(settings, /navigate\(moved, \{ replace: true \}\)/);
  assert.doesNotMatch(settings, /registry\(|page\("/, "no old category list is left");
  const needs = readFileSync(new URL("../src/admin/needsYou.js", import.meta.url), "utf8");
  assert.doesNotMatch(needs, /\/settings\/(security|tenants)\//);
  assert.equal((needs.match(/path: "\/settings\/data"/g) ?? []).length, 3);
});
