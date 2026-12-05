import { test } from "node:test";
import assert from "node:assert/strict";
import { candidateRows, disconnectWords, googleCard, googleReason, googleReturn, linkWords, postNote, withoutGoogleReturn } from "./googleProfile.js";

const base = { status: "not_connected", google_email: null, link: null, waiting: 0, can_connect: true, live: false };

test("not connected: what connecting gives, and the owner's action", () => {
  assert.deepEqual(googleCard(base, "owner"), { badge: "Not connected", tone: "", action: "connect", why: null,
    text: "Connect Google to bring your Google reviews in and post the replies you approve." });
});
test("only the owner connects; other roles get a plain reason and no action (D-90.1)", () => {
  for (const role of ["admin", "manager", "staff", "viewer"]) {
    const c = googleCard({ ...base, can_connect: false }, role);
    assert.equal(c.action, null, role);
    assert.equal(c.why, "Only the business owner can connect Google, because replies are posted on Google in the business's name. Ask the owner to connect it.", role);
  }
});
test("an owner the server still says no to gets the reason, not a dead button", () => {
  const c = googleCard({ ...base, can_connect: false }, "owner");
  assert.equal(c.action, null);
  assert.equal(c.why, "Google can't be connected right now. Sign in again with your two step code, and check the business isn't paused.");
});
test("an old typed link: not verified, connect to keep receiving reviews", () => {
  const c = googleCard({ ...base, link: { title: null, verification: "unverified" } }, "owner");
  assert.deepEqual([c.badge, c.tone, c.action], ["Not verified", "warning", "connect"]);
  assert.equal(c.text, "Your Google profile was added by typing its numbers, so it isn't confirmed. Connect Google to keep receiving reviews.");
});
test("connected and linked: off until switched on, then read every 6 hours", () => {
  const s = { ...base, status: "connected", google_email: "o***@example.com", link: { title: "Shop A", verification: "google_sign_in" } };
  assert.deepEqual(googleCard(s, "owner"), { badge: "Connected", tone: "success", action: "manage", why: null,
    text: "Linked to Shop A, signed in as o***@example.com. Reviews come in once the Zella Voice team switches Google reviews on." });
  assert.equal(googleCard({ ...s, live: true }, "manager").text, "Linked to Shop A, signed in as o***@example.com. Reviews are read every 6 hours.");
  assert.equal(googleCard({ ...s, live: true }, "manager").action, null);
});
test("signed in, profile not chosen yet", () => {
  const c = googleCard({ ...base, status: "connected", google_email: "o***@example.com" }, "owner");
  assert.deepEqual([c.badge, c.tone, c.action], ["Choose your profile", "warning", "choose"]);
  assert.equal(c.text, "Signed in as o***@example.com. Choose which Google profile belongs to this business.");
});
test("sign in refused by Google, and disconnected: with the waiting replies counted", () => {
  const r = googleCard({ ...base, status: "needs_reconnect", waiting: 2, link: { title: "Shop A", verification: "google_sign_in" } }, "owner");
  assert.deepEqual([r.badge, r.tone, r.action], ["Reconnect needed", "danger", "connect"]);
  assert.equal(r.text, "Google stopped accepting the sign in, so reviews aren't read and replies aren't posted. Connect Google again. 2 approved replies are waiting to post.");
  const d = googleCard({ ...base, status: "disconnected", waiting: 1, link: { title: "Shop A", verification: "unverified" } }, "owner");
  assert.deepEqual([d.badge, d.tone, d.action], ["Disconnected", "", "connect"]);
  assert.equal(d.text, "Google is disconnected. 1 approved reply is waiting: it posts if you connect the same profile within 7 days.");
});
test("the profiles Google listed: which can be linked, and why not", () => {
  assert.deepEqual(candidateRows([
    { id: "c1", title: "Shop A", address_line: "1 Main St", can_link: true, reason: null },
    { id: "c2", title: "Shop B", address_line: null, can_link: false, reason: "not_verified" },
    { id: "c3", title: "Shop C", address_line: null, can_link: false, reason: "google_role" },
    null, { id: 5 },
  ]), [
    { id: "c1", title: "Shop A", address: "1 Main St", canLink: true, why: null },
    { id: "c2", title: "Shop B", address: "", canLink: false, why: "Google hasn't verified this profile yet. Verify it in Google first." },
    { id: "c3", title: "Shop C", address: "", canLink: false, why: "You need to be an owner or manager of this profile in Google." },
  ]);
  assert.deepEqual(candidateRows(undefined), []);
});
test("linking: past tense, with any replies that won't go to the new profile", () => {
  assert.equal(linkWords({ location_title: "Shop A", not_posted: 0 }), "Linked to Shop A.");
  assert.equal(linkWords({ location_title: "Shop B", not_posted: 2 }), "Linked to Shop B. 2 approved replies were for your other profile, so they weren't posted.");
});
test("disconnect: truthful about Google's answer", () => {
  assert.equal(disconnectWords(true), "Google disconnected.");
  assert.equal(disconnectWords(null), "Google disconnected.");
  assert.equal(disconnectWords(false), "Disconnected here. Google didn't confirm it removed access, so remove Zella Voice in your Google account settings too.");
});
test("errors say what happened, whether anything was saved, and what to do", () => {
  assert.equal(googleReason("linked_elsewhere"), "Another business on Zella Voice already linked this Google profile. Nothing was changed. Contact Zella Voice support if it's yours.");
  assert.equal(googleReason("google_list_unavailable"), "You're signed in, but Google didn't send your profiles. Connect Google again to see them.");
  assert.equal(googleReason("not_allowed"), "Only the business owner can connect Google. Nothing was changed.");
  assert.equal(googleReason("whatever"), "Something went wrong. Nothing was changed. Try again.");
});
test("back from Google: cancelled or failed, in words", () => {
  assert.deepEqual(googleReturn("?google=cancelled&reason=access_denied"), { tone: "warning", text: "Google wasn't connected: access wasn't allowed on Google's page." });
  assert.deepEqual(googleReturn("?google=error&reason=link_expired"), { tone: "error", text: "Google wasn't connected: the sign in took too long or was already used. Start again." });
  assert.equal(googleReturn("?tab=all"), null);
});
test("a reply's last try, in words (D-90.3)", () => {
  assert.equal(postNote({ post_error: "other_profile" }), "Not posted: a different Google profile was connected");
  assert.equal(postNote({ post_error: "google_disconnected" }), "Not posted: Google was disconnected");
  assert.equal(postNote({ post_error: "Google answered 503" }), "Last try: Google answered 503");
  assert.equal(postNote({ post_error: null }), null);
});
test("the return notice is read once: google and reason leave the address, anything else stays", () => {
  assert.equal(withoutGoogleReturn("?google=cancelled&reason=access_denied"), "");
  assert.equal(withoutGoogleReturn("?tab=all&google=error&reason=link_expired"), "?tab=all");
  assert.equal(withoutGoogleReturn("?tab=all"), "?tab=all");
  assert.equal(withoutGoogleReturn(""), "");
});

// CodeAnt (PR #271): connected and linked, someone who isn't the owner still sees why there is no button (UX-3 words),
// and the Google list's keyboard focus ring is opaque (UX-17, UX-19: never the translucent ring token alone).
test("connected and linked: a non owner is told only the owner changes or disconnects Google", () => {
  const s = { ...base, status: "connected", google_email: "o***@example.com", link: { title: "Shop A", verification: "google_sign_in" } };
  for (const role of ["admin", "manager", "staff", "viewer"]) {
    const c = googleCard(s, role);
    assert.equal(c.action, null, role);
    assert.equal(c.why, "Only the business owner can change or disconnect Google, because replies are posted on Google in the business's name.", role);
  }
  assert.equal(googleCard(s, "owner").why, null);
});
test("the profile list's focus ring is an opaque color", async () => {
  const { readFileSync } = await import("node:fs");
  const css = readFileSync(new URL("./BusinessApp.css", import.meta.url), "utf8");
  const rule = css.match(/\.rv-choice:focus-visible\s*\{([^}]*)\}/);
  assert.ok(rule, "a focus rule for the profile list");
  assert.match(rule[1], /outline:\s*2px solid var\(--ba-primary\)/);
});

// CodeAnt (PR #271): the finish answer belongs to the business that started the sign in (google-profile says which);
// after a switch to another business the list is not shown there. And a sign in waiting for its profile still counts
// the approved replies waiting to post.
test("the finish answer is shown only on the business that started the sign in", async () => {
  const { finishResult } = await import("./googleProfile.js");
  const list = [{ id: "c1", title: "Shop A", can_link: true }];
  assert.deepEqual(finishResult({ ok: true, business_id: "b1", candidates: list }, "b1"), { choices: list });
  assert.deepEqual(finishResult({ ok: true, business_id: "b2", candidates: list }, "b1"),
    { banner: { tone: "warning", text: "That Google sign in was for another business on your account. Open that business to choose its profile. Nothing was linked here." } });
  assert.equal(finishResult({ ok: false, error: "link_expired" }, "b1").banner.tone, "error");
});
test("signed in, choosing a profile: approved replies waiting are counted", () => {
  const c = googleCard({ ...base, status: "connected", google_email: "o***@example.com", waiting: 2 }, "owner");
  assert.equal(c.text, "Signed in as o***@example.com. Choose which Google profile belongs to this business. 2 approved replies are waiting to post.");
});
