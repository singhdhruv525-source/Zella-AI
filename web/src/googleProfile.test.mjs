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
  // UX review of #271 (M3): the server gives no reason here, so the page doesn't guess one
  assert.equal(c.why, "Google can't be connected right now. If it keeps happening, contact Zella Voice support.");
});
test("an old typed link: not verified, connect to keep receiving reviews", () => {
  const c = googleCard({ ...base, link: { title: null, verification: "unverified" } }, "owner");
  assert.deepEqual([c.badge, c.tone, c.action], ["Not verified", "warning", "connect"]);
  assert.equal(c.text, "Your Google profile was added by typing its numbers, so it isn't confirmed. Connect Google to keep receiving reviews.");
});
test("connected and linked: off until switched on, then read every hour", () => {
  const s = { ...base, status: "connected", google_email: "o***@example.com", link: { title: "Shop A", verification: "google_sign_in" } };
  assert.deepEqual(googleCard(s, "owner"), { badge: "Connected", tone: "success", action: "manage", why: null,
    text: "Linked to Shop A, signed in as o***@example.com. Reviews come in once the Zella Voice team switches Google reviews on." });
  assert.equal(googleCard({ ...s, live: true }, "manager").text, "Linked to Shop A, signed in as o***@example.com. Reviews are read every hour.");
  assert.equal(googleCard({ ...s, live: true }, "manager").action, null);
});
test("signed in, profile not chosen yet", () => {
  const c = googleCard({ ...base, status: "connected", google_email: "o***@example.com" }, "owner");
  assert.deepEqual([c.badge, c.tone, c.action], ["Choose your profile", "warning", "choose"]);
  assert.equal(c.text, "Signed in as o***@example.com. Choose which Google profile belongs to this business.");
});
test("sign in refused by Google, and disconnected: with the waiting replies counted", () => {
  const r = googleCard({ ...base, status: "needs_reconnect", waiting: 2, link: { title: "Shop A", verification: "google_sign_in" } }, "owner");
  assert.deepEqual([r.badge, r.tone, r.action], ["Needs reconnecting", "danger", "connect"]);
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
    { id: "c1", title: "Shop A", address: "1 Main St", canLink: true, why: null, elsewhere: null },
    { id: "c2", title: "Shop B", address: "", canLink: false, why: "Google hasn't verified this profile yet. Verify it in Google first.", elsewhere: null },
    { id: "c3", title: "Shop C", address: "", canLink: false, why: "You need to be an owner or manager of this profile in Google.", elsewhere: null },
  ]);
  assert.deepEqual(candidateRows(undefined), []);
});
test("linking: past tense, with any replies that won't go to the new profile", () => {
  assert.equal(linkWords({ location_title: "Shop A", not_posted: 0 }), "Linked to Shop A.");
  assert.equal(linkWords({ location_title: "Shop B", not_posted: 2 }), "Linked to Shop B. 2 approved replies were for your other profile, so they weren't posted.");
});
test("disconnect: truthful about Google's answer", () => {
  // UX review of #271 (M5): says Zella Voice did it, and what stopped
  assert.equal(disconnectWords(true), "Disconnected from Google. Zella Voice no longer reads your reviews or posts replies.");
  // CodeAnt on #271: null is "already disconnected, nothing sent to Google", never a confirmation
  assert.equal(disconnectWords(null), "Google was already disconnected. If Zella Voice still shows in your Google account settings, remove it there.");
  assert.equal(disconnectWords(false), "Disconnected here. Google didn't confirm it removed access, so remove Zella Voice in your Google account settings too.");
});
test("errors say what happened, whether anything was saved, and what to do", () => {
  assert.equal(googleReason("linked_elsewhere"), "Another business on Zella Voice already linked this Google profile. Nothing was changed. Contact Zella Voice support if it's yours.");
  assert.equal(googleReason("google_list_unavailable"), "You're signed in, but Google didn't send your profiles. Connect Google again to see them.");
  assert.equal(googleReason("not_allowed"), "Only the business owner can connect Google. Nothing was changed.");
  // UX review of #271 (M6, S3)
  assert.equal(googleReason("whatever"), "Google wasn't connected. Nothing was changed. Try again, or contact Zella Voice support if it keeps happening.");
  assert.equal(googleReason("sign_in_required"), "You've been signed out. Sign in again and try once more.");
});
test("back from Google: cancelled or failed, in words", () => {
  assert.deepEqual(googleReturn("?google=cancelled&reason=access_denied"), { tone: "warning", text: "Google wasn't connected: access wasn't allowed on Google's page." });
  assert.deepEqual(googleReturn("?google=error&reason=link_expired"), { tone: "error", text: "Google wasn't connected: the sign in took too long or was already used. Start again." });
  assert.equal(googleReturn("?tab=all"), null);
});
test("a reply's last try, in words (D-90.3)", () => {
  assert.equal(postNote({ status: "failed", post_error: "other_profile" }), "Not posted: a different Google profile was connected");
  assert.equal(postNote({ status: "failed", post_error: "google_disconnected" }), "Not posted: Google was disconnected");
  // UX review of #271 (M1): never the raw error to the business (SEC-14)
  assert.equal(postNote({ status: "failed", post_error: "Google answered 503" }), "Not posted: Google didn't accept the reply. Try posting it again.");
  // the database's own endings: with no answer the reply may be on Google, so the page never says it wasn't posted
  for (const e of ["No answer came back from Google. Check the reply on Google before you try again.", "Google answered nothing"]) {
    assert.equal(postNote({ status: "failed", post_error: e }), "No answer came back from Google, so the reply may be there. Check it on Google before you try again.");
  }
  assert.match(postNote({ status: "failed", post_error: "Zella Voice couldn't use this business's Google sign-in to post it." }), /couldn't use your Google sign in/);
  assert.match(postNote({ status: "failed", post_error: "Zella Voice couldn't check the review on Google before posting (it answered 503)." }), /^Not posted: we couldn't check the review/);
  assert.match(postNote({ status: "failed", post_error: "Google didn't give Zella Voice access to post it (it answered 500)." }), /^Not posted: Google didn't give Zella Voice access/);
  assert.equal(postNote({ status: "failed", post_error: null }), null);
  // CodeAnt nitpick on #271: a reopened reply keeps its old post_error in the database; it isn't shown beside a new draft
  for (const status of ["drafted", "approved", "posting", "posted"]) assert.equal(postNote({ status, post_error: "google_disconnected" }), null, status);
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
  // CodeAnt on #271: the connection was saved but the list wasn't: never "nothing was changed"
  assert.deepEqual(finishResult({ ok: false, error: "try_again", saved: true }, "b1"),
    { banner: { tone: "warning", text: "You're signed in to Google, but your profiles didn't load. Use Choose your profile to see them." } });
});
test("signed in, choosing a profile: approved replies waiting are counted", () => {
  const c = googleCard({ ...base, status: "connected", google_email: "o***@example.com", waiting: 2 }, "owner");
  assert.equal(c.text, "Signed in as o***@example.com. Choose which Google profile belongs to this business. 2 approved replies are waiting to post.");
});

// Owner review and UX review of #271 (MUST 1, M4): the approve button and its answer say what will really happen
test("approving: the button and its answer follow whether Google reviews are on and the profile is connected", async () => {
  const { approveLabel, approvedWords } = await import("./googleProfile.js");
  const linked = { verification: "google_sign_in", status: "active" };
  assert.equal(approveLabel({ provider: "manual" }, { live: true, source: linked }), "Approve and copy");
  assert.equal(approveLabel({ provider: "google", origin_known: true, origin_linked: true }, { live: true, source: linked }), "Approve and post");
  assert.equal(approveLabel({ provider: "google", origin_known: true, origin_linked: true }, { live: false, source: linked }), "Approve");
  assert.equal(approveLabel({ provider: "google", origin_known: false }, { live: true, source: linked }), "Approve");
  // the link stopped after 5 failed reads, or isn't verified: nothing will post, so the button doesn't say so
  assert.equal(approveLabel({ provider: "google", origin_known: true, origin_linked: true }, { live: true, source: { ...linked, status: "error" } }), "Approve");
  assert.equal(approveLabel({ provider: "google", origin_known: true, origin_linked: true }, { live: true, source: { verification: "unverified", status: "active" } }), "Approve");
  // CodeAnt P2 on #271: a review from another profile than the one linked now (or with the connection needing a new
  // sign-in) never posts to it, so the button never promises a post; the server says per review (origin_linked)
  assert.equal(approveLabel({ provider: "google", origin_known: true, origin_linked: false }, { live: true, source: linked }), "Approve");
  assert.equal(approveLabel({ provider: "google", origin_known: true }, { live: true, source: linked }), "Approve");
  assert.equal(approvedWords("will_post", { live: true, source: linked }, { origin_known: true }), "Approved. It will be posted on Google in the next few minutes.");
  // the screen team's words for each case (UX writer, owner-reviewer 271.md MUST 1, D-90.3; CodeAnt P2 on #271)
  const ON = "Approved. It will post once the Zella Voice team switches Google reviews on.";
  const WAIT = "Approved. Google isn't connected right now, so it can't post yet. It will post if the Google profile it came from is connected within 7 days of the disconnect. If not, it won't be posted, and the reply is kept.";
  const WAIT_OFF = "Approved. Google isn't connected right now, so it can't post yet. It will post only if the Google profile it came from is connected within 7 days of the disconnect and the Zella Voice team switches Google reviews on. If not, it won't be posted, and the reply is kept.";
  const OTHER = "Approved, but it won't be posted. This review came from a different Google profile than the one connected now. The reply is kept in its history.";
  // 1. linked, from that profile, Google reviews off
  assert.equal(approvedWords("waiting_for_google", { live: false, source: linked }, { origin_known: true, origin_linked: true }), ON);
  // 2. Google not connected (disconnected, refused or a new sign-in needed), with reviews on and off
  assert.equal(approvedWords("waiting_for_google", { live: true, source: { verification: "unverified" } }, { origin_known: true }), WAIT);
  assert.equal(approvedWords("waiting_for_google", { live: false, source: null }, { origin_known: true }), WAIT_OFF);
  assert.equal(approvedWords("waiting_for_google", { live: true, source: linked }, { origin_known: true, origin_linked: false, origin_other_profile: false }), WAIT);
  assert.equal(approvedWords("waiting_for_google", { live: false, source: linked }, { origin_known: true, origin_linked: false, origin_other_profile: false }), WAIT_OFF);
  // 3. another profile is linked and connected now: never posts, never "waiting"
  assert.equal(approvedWords("waiting_for_google", { live: true, source: linked }, { origin_known: true, origin_linked: false, origin_other_profile: true }), OTHER);
  assert.equal(approvedWords("waiting_for_google", { live: false, source: linked }, { origin_known: true, origin_linked: false, origin_other_profile: true }), OTHER);
  // D-90.3 option A: a review from before the Google sign in never posts; say so and what to do
  assert.equal(approvedWords("waiting_for_google", { live: true, source: linked }, { origin_known: false }),
    "Approved, but it won't be posted. This review came in before Google was connected, so post this reply on Google yourself.");
});

// CodeAnt on #271: after 5 failed reads the link stops, so the card never promises reviews every hour
test("connected, but Google stopped answering: the card says so", () => {
  const s = { ...base, status: "connected", live: true, google_email: "o***@example.com", link: { title: "Shop A", verification: "google_sign_in" } };
  assert.equal(googleCard(s, "owner", { status: "active" }).text, "Linked to Shop A, signed in as o***@example.com. Reviews are read every hour.");
  const c = googleCard(s, "owner", { status: "error" });
  assert.deepEqual([c.badge, c.tone, c.action], ["Stopped", "danger", "manage"]);
  assert.equal(c.text, "Linked to Shop A, but Google didn't answer 5 times in a row, so reviews aren't read and replies aren't posted. Disconnect, then connect Google again to start again.");
});

// Owner review of #271 (MUST 2): a profile somewhere else is shown before it is linked, never blocked
test("a profile whose address isn't in the business's city asks before linking", () => {
  const rows = candidateRows([{ id: "c1", title: "Bright Smile Dental", address_line: "120 Main St, Springfield, IL", can_link: true, other_place: true, business_place: "New York, NY" },
    { id: "c2", title: "Bright Smile NY", address_line: "5 Broadway, New York, NY", can_link: true, other_place: false, business_place: "New York, NY" }]);
  assert.deepEqual(rows[0].elsewhere, { title: "Link a profile in another place?",
    text: "This profile's address is 120 Main St, Springfield, IL. This business is in New York, NY. Replies post in this profile's name." });
  assert.equal(rows[1].elsewhere, null);
});

// The Reviews page uses these words (owner, UX and CodeAnt reviews of #271)
test("the Reviews page wires the approve words, the link state, the place check and the phone layout", async () => {
  const { readFileSync } = await import("node:fs");
  const page = readFileSync(new URL("./ReviewsPage.jsx", import.meta.url), "utf8");
  const css = readFileSync(new URL("./BusinessApp.css", import.meta.url), "utf8");
  assert.match(page, /approveLabel\(review, list\)/);
  assert.match(page, /onNotice\(approvedAfter\(data, await fresh\(\), review\)\)/);
  assert.doesNotMatch(page, /"Approve and post"|It posts once Google is connected/);
  assert.match(page, /googleCard\(s, workspace\.role, source, \{ listFailed \}\)/);
  assert.match(page, /<GoogleCard workspace=\{workspace\} source=\{data\?\.source\} listFailed=\{!!error\}/);
  assert.match(page, /if \(r\.elsewhere && ask\?\.id !== r\.id\) \{ goTo\.current = "ask"; return setAsk\(r\); \}/);
  assert.match(page, />Choose another profile</);
  assert.match(page, />\{busy === ask\.id \? "Linking…" : "Link it anyway"\}</);
  // promises only what is true (BRD-5), and the average is across every site
  assert.match(page, /sub="Each review gets a draft reply\. Nothing is posted until you approve it\."/);
  assert.match(page, /<span>Average across all sites<\/span>/);
  // phone layout is under 768 wide (the Modal's bottom sheet): the Google buttons fill the width there, and the
  // confirmation buttons are 44 px
  assert.match(css, /@media \(max-width: 767px\) \{\s*\.rv-google-head \.ba-pill \{ margin-left: 0; \}\s*\.rv-google-actions \.ba-btn \{ flex: 1 1 100%; \}\s*\.rv-confirm \.ba-btn \{ min-height: 44px; flex: 1 1 100%; \}/);
  assert.equal((page.match(/className="ba-form-actions rv-confirm"/g) ?? []).length, 2);
});

// CodeAnt round on #271 (0a01fbac): coordinator's words, without "has been refreshed", since the refresh can fail too
const LOST = "We didn't get an answer, so we can't tell if this went through. Check Google's status on this page before you try again.";
test("an answer that never arrived never says nothing changed (finish, link or disconnect)", async () => {
  const { finishResult, lostAnswer } = await import("./googleProfile.js");
  assert.deepEqual(lostAnswer(), { ok: false, error: "no_answer" });
  assert.equal(googleReason("no_answer"), LOST);
  assert.deepEqual(finishResult(lostAnswer(), "b1"), { banner: { tone: "warning", text: LOST } });
});
test("a list Google cut short says so; a complete or unknown one claims nothing", async () => {
  const { finishResult, listNote } = await import("./googleProfile.js");
  const list = [{ id: "c1", title: "Shop A", can_link: true }, { id: "c2", title: "Shop B", can_link: true }];
  assert.deepEqual(finishResult({ ok: true, business_id: "b1", candidates: list, complete: false }, "b1"), { choices: list, complete: false });
  assert.equal(listNote(list, false), "Only the first 2 profiles Google listed are shown. If this business's profile isn't one of them, contact Zella Voice support.");
  assert.equal(listNote(list.slice(0, 1), false), "Only the first profile Google listed is shown. If this business's profile isn't one of them, contact Zella Voice support.");
  assert.equal(listNote(list, true), null);
  assert.equal(listNote(list, undefined), null);
});
test("connected, but the reviews list didn't load: no claim that reviews are read", () => {
  const s = { ...base, status: "connected", live: true, google_email: "o***@example.com", link: { title: "Shop A", verification: "google_sign_in" } };
  const c = googleCard(s, "owner", undefined, { listFailed: true });
  assert.equal(c.text, "Linked to Shop A, signed in as o***@example.com. We couldn't check whether reviews are being read.");
  assert.equal(c.retry, true);
  assert.equal(c.badge, "Connected");
  assert.equal(googleCard(s, "owner", { status: "active" }).retry, undefined);
  assert.match(googleCard(s, "owner", { status: "active" }).text, /Reviews are read every hour\.$/);
});
test("the disconnect question says approved replies also need Google reviews switched on", async () => {
  const { disconnectQuestion } = await import("./googleProfile.js");
  assert.equal(disconnectQuestion(true), "Zella Voice stops reading your Google reviews and posting replies. Reviews already here stay. Approved replies wait 7 days and post if you connect this same profile again.");
  assert.equal(disconnectQuestion(false), "Zella Voice stops reading your Google reviews and posting replies. Reviews already here stay. Approved replies wait 7 days and post only if you connect this same profile again and the Zella Voice team switches Google reviews on.");
});
test("approving: the words come from a fresh read, never a stale copy of the list", async () => {
  const { approvedAfter, approvedWords } = await import("./googleProfile.js");
  const review = { id: "r1", provider: "google", origin_known: true, origin_linked: true };
  // loaded while Google reviews were off and the profile connected; since then the team switched them on and another
  // tab disconnected Google: the fresh list says so, and the fresh review is no longer linked
  const stale = { live: false, source: { verification: "google_sign_in", status: "active" } };
  const fresh = { live: true, source: { verification: "google_sign_in", status: "disconnected" }, reviews: [{ ...review, origin_linked: false }] };
  assert.equal(approvedAfter("waiting_for_google", fresh, review), approvedWords("waiting_for_google", fresh, { ...review, origin_linked: false }));
  assert.notEqual(approvedAfter("waiting_for_google", fresh, review), approvedWords("waiting_for_google", stale, review));
  // the review isn't in the fresh page: never its pre-approval row (CodeAnt on #271, googleProfile.js:208), neutral words
  assert.equal(approvedAfter("waiting_for_google", { ...fresh, reviews: [] }, review), "Approved. It can't post yet. Google's status is at the top of this page.");
  assert.equal(approvedAfter("waiting_for_google", null, review), "Approved. It can't post yet. Google's status is at the top of this page.");
  // will_post is promised only when the fresh read still says so (CodeAnt nitpick on #271, googleProfile.js:186): live,
  // linked and connected, this review from that profile; a disconnect or a profile change meanwhile reads as waiting
  const live = { live: true, source: { verification: "google_sign_in", status: "active" }, reviews: [review] };
  assert.equal(approvedAfter("will_post", live, review), "Approved. It will be posted on Google in the next few minutes.");
  assert.equal(approvedAfter("will_post", fresh, review), approvedWords("waiting_for_google", fresh, { ...review, origin_linked: false }));
  assert.equal(approvedAfter("will_post", null, review), "Approved. Google's status is at the top of this page.");
  assert.equal(approvedAfter("will_post", { ...live, reviews: [] }, review), "Approved. Google's status is at the top of this page.");
});
test("the Reviews page: lost answers, the cut list, the phone buttons and the announced load error", async () => {
  const { readFileSync } = await import("node:fs");
  const page = readFileSync(new URL("./ReviewsPage.jsx", import.meta.url), "utf8");
  const css = readFileSync(new URL("./BusinessApp.css", import.meta.url), "utf8");
  assert.match(page, /return \(await error\.context\?\.json\?\.\(\)\) \?\? lostAnswer\(\); \} catch \{ return lostAnswer\(\); \}/);
  assert.match(page, /listNote\(rows, complete\)/);
  assert.match(page, /if \(f\.choices\) \{ setChoices\(f\.choices\); setComplete\(f\.complete\); \}/);
  assert.match(page, /<p className="rv-google-text" role="alert">\{statusFailed\(after\)\}/);
  assert.match(page, /description=\{disconnectQuestion\(live\)\}/);
  assert.match(page, /onNotice\(approvedAfter\(data, await fresh\(\), review\)\)/);
  assert.match(page, /listFailed=\{!!error\}/);
  // the two confirmation buttons wrap, and stack full width on a phone
  assert.match(css, /\.rv-confirm \{ flex-wrap: wrap; \}/);
  assert.match(css, /@media \(max-width: 767px\) \{[^}]*\}\s*\.rv-google-actions \.ba-btn \{ flex: 1 1 100%; \}\s*\.rv-confirm \.ba-btn \{ min-height: 44px; flex: 1 1 100%; \}/);
});

// CodeAnt on #271 (ReviewsPage.jsx:290): the card stays busy until the fresh read and the notice are done, so a second
// click can't change a just-approved reply meanwhile
test("the review card stays busy until the approval's fresh read is done", async () => {
  const { readFileSync } = await import("node:fs");
  const page = readFileSync(new URL("./ReviewsPage.jsx", import.meta.url), "utf8");
  const decide = page.slice(page.indexOf("async function decide(action)"), page.indexOf("const editable ="));
  assert.ok(decide.indexOf("setBusy(false)") > decide.indexOf("await fresh()"), "busy is cleared after the fresh read");
  assert.match(decide, /finally \{ setBusy\(false\); \}/);
  assert.match(page, /onNotice\(approvedAfter\(data, await fresh\(\), review\)\)/);
});

// CodeAnt nitpick on #268: a paused or closed business's choices come back can_link false, business_not_active
test("a choice refused because the business is paused or closed says so", async () => {
  const { candidateRows } = await import("./googleProfile.js");
  const [row] = candidateRows([{ id: "c1", title: "Shop", can_link: false, reason: "business_not_active" }]);
  assert.equal(row.why, "This business is paused or closed, so no profile can be linked now.");
});

// CodeAnt on #271: the button pressed disappears with its view, so focus is moved on purpose (in a real browser:
// tests/browser/google-profile-choose.cjs), and a review's buttons wait for the list too
test("the chooser moves focus into its question and back, and a review waits for the list", async () => {
  const { readFileSync } = await import("node:fs");
  const page = readFileSync(new URL("./ReviewsPage.jsx", import.meta.url), "utf8");
  const choose = page.slice(page.indexOf("function ChooseProfile("), page.indexOf("function ConfirmDisconnect("));
  assert.match(choose, /goTo\.current = "ask"; return setAsk\(r\);/);
  assert.match(choose, /goTo\.current = ask\.id; setAsk\(null\);/);
  assert.match(choose, /<div ref=\{place\("ask"\)\} tabIndex=\{-1\} role="group" aria-label=\{ask\.elsewhere\.title\}/);
  const decide = page.slice(page.indexOf("async function decide(action)"), page.indexOf("const editable ="));
  assert.equal(decide.match(/onChanged\(\)/g).length, decide.match(/await onChanged\(\)/g).length);
});

// CodeAnt on #271: the status couldn't be read again after something was saved, and the page said "Nothing changed."
test("a status that can't be read says what is known about the last action, never that nothing changed after one", async () => {
  const { afterFinish, statusFailed } = await import("./googleProfile.js");
  assert.equal(statusFailed(null), "Google's status didn't load. Nothing changed.");
  assert.equal(statusFailed("saved"), "That was saved, but this page couldn't refresh Google's status.");
  assert.equal(statusFailed("unknown"), "Google's status didn't load, so we can't tell if that went through.");
  assert.equal(afterFinish({ ok: true, business_id: "b1", candidates: [] }, "b1"), "saved");
  assert.equal(afterFinish({ ok: false, error: "google_list_unavailable", saved: true }, "b1"), "saved");
  assert.equal(afterFinish({ ok: false, error: "no_answer" }, "b1"), "unknown");
  assert.equal(afterFinish({ ok: false, error: "scope_missing" }, "b1"), null);
  assert.equal(afterFinish({ ok: true, business_id: "b2", candidates: [] }, "b1"), null, "saved for another business, not here");
  assert.doesNotMatch(googleReason("no_answer"), /refreshed/, "the refresh itself may have failed");
  const { readFileSync } = await import("node:fs");
  const page = readFileSync(new URL("./ReviewsPage.jsx", import.meta.url), "utf8");
  const card = page.slice(page.indexOf("function GoogleCard("), page.indexOf("function ReviewCard("));
  assert.equal(card.match(/status\.reload\(\)/g).length, 1, "every read after an action goes through again(), which says what it follows");
  assert.match(card, /onRefresh=\{\(\) => \{ again\("unknown"\)/);
  assert.match(card, /onLinked=\{\(m\) => \{ setChoices\(null\); onNotice\(m\); again\("saved"\)/);
  assert.match(card, /setConfirm\(false\); onNotice\(m\); again\("saved"\)/);
});

// CodeAnt nitpick on #271: 44px is for touch screens (docs/DESIGN_SYSTEM.md); one rule for every CRM button does it
test("the Google card's buttons have the usual desktop size", async () => {
  const { readFileSync } = await import("node:fs");
  const css = readFileSync(new URL("./BusinessApp.css", import.meta.url), "utf8");
  assert.doesNotMatch(css, /\.rv-google-actions \.ba-btn \{ min-height/);
});
