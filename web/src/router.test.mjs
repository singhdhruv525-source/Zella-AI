// node --test web/src/router.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { segments } from "./router.js";

test("segments() decodes normal parts and never throws on malformed encoding", () => {
  assert.deepEqual(segments("/app/records/hair%20color"), ["app", "records", "hair color"]);
  assert.deepEqual(segments("/app/%"), ["app", "%"]);
  assert.deepEqual(segments("/app/%E0%A4%A/x"), ["app", "%E0%A4%A", "x"]);
  assert.deepEqual(segments(""), []);
  assert.deepEqual(segments(undefined), []);
});

test("history navigation notifies on Back and Forward, but not ordinary navigation or a refused Back", async () => {
  const browser = new EventTarget();
  browser.location = { pathname: "/businesses", search: "" };
  browser.history = {
    state: { zellaPosition: 0 },
    replaceState(state) { this.state = state; },
    pushState(state, _unused, path) {
      this.state = state;
      const url = new URL(path, "https://test.example");
      browser.location = { pathname: url.pathname, search: url.search };
    },
  };
  browser.confirm = () => false;
  globalThis.window = browser;
  try {
    const { navigate, addLeaveGuard } = await import("./router.js?history-test");
    const visited = [];
    browser.addEventListener("zella:history", () => visited.push(browser.location.search));
    function pop(search, position) {
      browser.location.search = search;
      const event = new Event("popstate");
      event.state = { zellaPosition: position };
      browser.dispatchEvent(event);
    }
    navigate("/businesses?stage=draft");
    assert.deepEqual(visited, []);
    pop("", 0);
    pop("?stage=draft", 1);
    assert.deepEqual(visited, ["", "?stage=draft"]);

    const removeGuard = addLeaveGuard(() => true);
    pop("", 0);
    assert.deepEqual(visited, ["", "?stage=draft"]);
    assert.equal(browser.location.search, "?stage=draft");
    removeGuard();
  } finally {
    delete globalThis.window;
  }
});
