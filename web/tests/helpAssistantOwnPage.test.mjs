// The Help assistant gets its own page below Support (owner, 21 Dec 2026: "bot should get own page below support"):
// its own sidebar item right under Support, Live chat moves there from Support, and Support is tickets only again.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ADMIN_SECTIONS, sectionLinks, visibleSections } from "../src/navigation/adminSections.js";
import { TABS } from "../src/admin/helpAssistant/helpAssistant.js";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const nav = async () => import("../src/admin/helpAssistant/helpAssistantNav.js");
const ID = "0f6e1c1a-2b3c-4d5e-8f90-123456789abc";

test("the sidebar: Help assistant is its own item, right below Support", () => {
  const keys = ADMIN_SECTIONS.map((s) => s.key);
  const support = keys.indexOf("Support");
  assert.ok(support >= 0);
  assert.equal(keys[support + 1], "Help assistant");
  const own = ADMIN_SECTIONS[support + 1];
  assert.deepEqual(own.pages, ["Help assistant"]);
  assert.equal(own.group, "Operations");
  assert.deepEqual(ADMIN_SECTIONS[support].pages, ["Support"]);
  // its own item: no row of links between Support and Help assistant any more
  assert.deepEqual(sectionLinks("Help assistant", () => true), []);
  assert.deepEqual(sectionLinks("Support", () => true), []);
  // same permission as Support: an admin without support.manage sees neither
  assert.deepEqual(visibleSections((p) => p !== "Support" && p !== "Help assistant").filter((s) => s.key === "Help assistant"), []);
});

test("the Help assistant page opens on Live chat, then Knowledge, Behavior and Test", async () => {
  assert.deepEqual(TABS.map(([k]) => k), ["chat", "knowledge", "behavior", "test"]);
  assert.equal(TABS[0][1], "Live chat");
  const { helpTabOf } = await nav();
  assert.equal(helpTabOf(undefined), "chat");
  assert.equal(helpTabOf("knowledge"), "knowledge");
  assert.equal(helpTabOf("behavior"), "behavior");
  assert.equal(helpTabOf("nonsense"), "chat");
});

test("old Support Live chat links open the Help assistant page", async () => {
  const { supportChatRedirect } = await nav();
  assert.equal(supportChatRedirect("/support/chat", ""), "/help-assistant/chat");
  assert.equal(supportChatRedirect("/support/live-chat", ""), "/help-assistant/chat");
  assert.equal(supportChatRedirect(`/support/chat/${ID}`, ""), `/help-assistant/chat/${ID}`);
  assert.equal(supportChatRedirect("/support", "?tab=chat"), "/help-assistant/chat");
  assert.equal(supportChatRedirect("/support", "?tab=live-chat"), "/help-assistant/chat");
  assert.equal(supportChatRedirect("/support", `?chat=${ID}`), `/help-assistant/chat/${ID}`);
  // tickets stay where they are
  assert.equal(supportChatRedirect("/support", ""), null);
  assert.equal(supportChatRedirect("/support", "?tab=tickets"), null);
  assert.equal(supportChatRedirect("/help-assistant/chat", ""), null);
  assert.equal(supportChatRedirect("/support/chat/not-an-id", ""), "/help-assistant/chat");
});

test("Support is tickets only; the waiting toast opens the Help assistant page", () => {
  const support = read("../src/admin/supportChat/SupportPage.jsx");
  assert.doesNotMatch(support, /import LiveChat/);
  assert.doesNotMatch(support, /"Live chat"/);
  const page = read("../src/admin/helpAssistant/HelpAssistantPage.jsx");
  assert.match(page, /<LiveChat\b/);
  const dash = read("../src/OwnerDashboard.jsx");
  const toast = dash.slice(dash.indexOf("<ChatWaitingToast"), dash.indexOf("/>", dash.indexOf("<ChatWaitingToast")));
  assert.match(toast, /navigate\(chatPath\(id\)\)/, "Join opens /help-assistant/chat/<id>");
  assert.match(toast, /navigate\(chatPath\(\)\)/, "Open Live chat opens /help-assistant/chat");
  assert.doesNotMatch(toast, /goTo\("Support"\)/);
  assert.match(dash, /supportChatRedirect\(/);
});
