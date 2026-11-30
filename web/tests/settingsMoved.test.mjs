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
  assert.equal(movedTo("ai", "registry"), "/agents");
  assert.equal(movedTo("offers"), "/offers");
  assert.equal(movedTo("offers", "rules"), "/offers");
  assert.equal(movedTo("support", "logs"), "/operations");
});

test("pages that stay are not forwarded", () => {
  for (const [s, p] of [["tenants", "onboarding"], ["tenants", null], ["users", "roles"], ["billing", "overview"], ["ai", "providers"], ["profile", "me"], [null, null]]) {
    assert.equal(movedTo(s, p), null, `${s}/${p}`);
  }
});

test("names of Object properties are not destinations", () => {
  for (const [s, p] of [["constructor", null], ["toString", null], ["__proto__", null], ["hasOwnProperty", "x"]]) {
    assert.equal(movedTo(s, p), null, `${s}/${p}`);
  }
});

test("the removed pages are gone from Settings, and Settings forwards before it loads", () => {
  for (const key of Object.keys(MOVED)) {
    const [cat, sub] = key.split("/");
    if (sub) {
      const block = settings.slice(settings.indexOf(`key: "${cat}"`), settings.indexOf("] },", settings.indexOf(`key: "${cat}"`)));
      assert.doesNotMatch(block, new RegExp(`page\\("${sub}"`), key);
    } else {
      assert.doesNotMatch(settings, new RegExp(`key: "${cat}", label`), key);
    }
  }
  assert.match(settings, /const moved = movedTo\(section, sub\);/);
  assert.match(settings, /navigate\(moved, \{ replace: true \}\)/);
});
