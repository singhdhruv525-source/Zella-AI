// #931 CodeAnt, fourth round (5005962440): leaving /help-assistant/behavior for the bare /help-assistant must show the
// default tab (Live chat). The dashboard turns the bare route's null into undefined, so the page must not treat
// "undefined" as "no change": any change of the address's tab picks the tab it names, or Live chat when it names none.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as nav from "../src/admin/helpAssistant/helpAssistantNav.js";

const page = readFileSync(new URL("../src/admin/helpAssistant/HelpAssistantPage.jsx", import.meta.url), "utf8");

test("a change of the address's tab picks that tab, or Live chat for the bare route", () => {
  assert.equal(typeof nav.routeTabChange, "function");
  assert.equal(nav.routeTabChange("behavior", undefined), "chat", "behavior to the bare route: Live chat");
  assert.equal(nav.routeTabChange("behavior", null), "chat");
  assert.equal(nav.routeTabChange("knowledge", "test"), "test");
  assert.equal(nav.routeTabChange(undefined, "behavior"), "behavior");
  assert.equal(nav.routeTabChange("behavior", "behavior"), null, "no change: the tab the person picked stays");
  assert.equal(nav.routeTabChange(undefined, undefined), null, "no change on the first render (the dev page's initial tab stays)");
  assert.equal(nav.routeTabChange(undefined, null), null, "null and undefined both mean the bare route");
});

test("the page follows routeTabChange, not a check for undefined", () => {
  assert.doesNotMatch(page, /sub !== undefined/);
  assert.match(page, /routeTabChange\(/);
});
