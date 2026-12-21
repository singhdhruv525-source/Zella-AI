// The Messaging page in the UI Kit (owner, 20 Dec 2026: five tabs, senders on the Providers page, a customer's email
// address masked by the database, a sender change with a reason).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { CHANNELS, SENDER_FOR, TABS, channelsFor, kindWords, mergeNewest, reasonError, routeFor, senderCheck, statusWords, tabPath, templateName } from "../src/admin/messaging/messagingKit.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const FILES = ["admin/MessagingPage.jsx", "admin/messaging/OverviewTab.jsx", "admin/messaging/DeliveryTab.jsx", "admin/messaging/TemplatesTab.jsx",
  "admin/messaging/OtherTabs.jsx", "admin/messaging/parts.jsx", "admin/ProvidersSender.jsx"];

test("five tabs in the approved order; old addresses go to their new place", () => {
  assert.deepEqual(TABS.map(([, l]) => l), ["Overview", "Delivery", "Templates", "Emails to businesses", "Consent"]);
  assert.deepEqual(routeFor(undefined), { tab: "overview" });
  assert.deepEqual(routeFor("templates"), { tab: "templates" });
  assert.deepEqual(routeFor("sms"), { tab: "delivery", channel: "sms", redirect: "/messaging/delivery" });
  assert.deepEqual(routeFor("email"), { tab: "delivery", channel: "email", redirect: "/messaging/delivery" });
  assert.deepEqual(routeFor("compliance"), { tab: "consent", redirect: "/messaging/consent" });
  assert.equal(routeFor("providers").redirect, "/providers/telnyx");
  assert.equal(routeFor("nope").redirect, "/messaging");
  assert.equal(tabPath("overview"), "/messaging");
  assert.equal(tabPath("business-emails"), "/messaging/business-emails");
});

test("Delivery: texts and emails in one list, newest first; All reads both", () => {
  assert.deepEqual(CHANNELS.map(([k]) => k), ["all", "sms", "email"]);
  assert.deepEqual(channelsFor("all"), ["sms", "email"]);
  assert.deepEqual(channelsFor("sms"), ["sms"]);
  const rows = mergeNewest([{ channel: "sms", rows: [{ id: "a", created_at: "2026-12-20T10:00:00Z" }] }, { channel: "email", rows: [{ id: "b", created_at: "2026-12-20T11:00:00Z" }] }]);
  assert.deepEqual(rows.map((r) => [r.id, r.channel]), [["b", "email"], ["a", "sms"]]);
  assert.deepEqual(mergeNewest([{ channel: "sms", rows: null }]), []);
});

test("states in words: Sent never says Delivered without a receipt; types and templates in words, never keys", () => {
  assert.deepEqual(statusWords("sent"), { word: "Sent", tone: "info" });
  assert.deepEqual(statusWords("delivered"), { word: "Delivered", tone: "success" });
  assert.equal(statusWords("dry_run").word, "Test mode, not sent");
  assert.equal(statusWords("something_new").word, "Something new");
  assert.equal(kindWords("owner_email"), "Email to the owner");
  assert.equal(templateName("missed_call_follow_up"), "Missed call follow up");
  assert.equal(templateName(""), "Template");
  for (const f of ["admin/messaging/TemplatesTab.jsx", "admin/messaging/DeliveryTab.jsx"]) {
    assert.doesNotMatch(src(f), /<code>/, `${f} shows a raw key`);
    assert.doesNotMatch(src(f), /provider_id|Provider id/, `${f} shows a provider id`);
  }
});

test("the sender change: an E.164 number or an email address, and a reason of 10 to 500 characters", () => {
  assert.deepEqual(SENDER_FOR, { telnyx: "sms_from_number", resend: "email_from_address" });
  assert.equal(senderCheck("sms_from_number", "+1 (555) 123-4567", "Moving to the new line"), "");
  assert.match(senderCheck("sms_from_number", "5551234567", "Moving to the new line"), /country code/);
  assert.match(senderCheck("email_from_address", "nope", "Moving to the support mailbox"), /valid email/);
  assert.match(senderCheck("email_from_address", "support@example.com", "short"), /at least 10/);
  assert.equal(senderCheck("email_from_address", "", "Clearing it for now, using each business's own"), "");
  const card = src("admin/ProvidersSender.jsx");
  assert.match(card, /callOwnerFunction\("platform_setting_save", \{ key: settingKey, value: value\.trim\(\), reason: reason\.trim\(\) \}\)/);
  assert.match(src("admin/ProvidersPage.jsx"), /SENDER_FOR\[p\.key\] && <SenderCard/);
});

test("Send again and saving a template ask for a reason first", () => {
  assert.equal(reasonError("ab"), "Give a short reason. It goes in the activity log.");
  assert.equal(reasonError("Customer asked"), "");
  assert.match(src("admin/messaging/DeliveryTab.jsx"), /rpc\("zella_admin_message_retry", \{ p_channel: channel, p_id: id, p_reason: reason \}\)/);
  assert.match(src("admin/messaging/TemplatesTab.jsx"), /rpc\("zella_admin_template_save", \{ p_id: t\.id, p_subject: subject, p_body: body, p_reason: reason \}\)/);
});

test("one page in the UI Kit: kit components, no old classes, vendors with their role, Zella Voice in full", () => {
  for (const f of FILES) {
    const s = src(f);
    assert.doesNotMatch(s, /className="(owner-|ao-|op-|be-|bd-|zp-)/, f);
    assert.doesNotMatch(s, /#[0-9a-fA-F]{6}\b/, `${f}: no raw colours`);
    assert.doesNotMatch(s, /\bZella\b(?! Voice)/, `${f}: the brand in full`);
    assert.doesNotMatch(s, /partner/i, `${f}: no partner on screen`);
    // what can reach the screen: the code without its comments and without the one permission check of the buttons
    const shown = s.replace(/^\s*\/\/.*$/gm, "").replace(/\{\/\*[\s\S]*?\*\/\}/g, "").replace(/can\(me, "comms\.manage"\)/g, "");
    assert.doesNotMatch(shown, /comms\.manage|platform\.configure|\.sql\b|web\/src/, `${f}: no permission keys or file names on screen`);
  }
  const o = src("admin/messaging/OverviewTab.jsx");
  assert.match(o, /"Telnyx, the phone carrier"/);
  assert.match(o, /"Resend, the email service"/);
  assert.match(o, /navigate\("\/providers"\)/);
  assert.doesNotMatch(src("admin/BusinessEmails.jsx").replace(/^\s*\/\/.*$/gm, ""), /web\/src\/emails|Needs sql\/|<code>/);
});
