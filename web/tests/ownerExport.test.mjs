// D-88 (owner, 4 Dec 2026): only the business's owner asks for a whole business export; it goes to them by email; the
// pop-up "Your export has been mailed." appears only once the email is really on its way (UX-2); Zella Voice admins
// can't ask and the approval shows only who asked and when.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("the pop-up: only the owner's own export, only once its email is sent or queued with email live, only until closed", async () => {
  const { exportToAnnounce, exportWords } = await import("../src/ownerExport.js");
  const job = (o) => ({ id: "j1", status: "ready", mine: true, email: "queued", notice_seen: false, email_to: "owner@example.com", ...o });
  assert.equal(exportToAnnounce([job({})])?.id, "j1");
  assert.equal(exportToAnnounce([job({ email: "sent" })])?.id, "j1");
  for (const email of ["none", "not_sent", "not_sent_email_off", undefined]) assert.equal(exportToAnnounce([job({ email })]), null, String(email));
  assert.equal(exportToAnnounce([job({ notice_seen: true })]), null, "closed already");
  assert.equal(exportToAnnounce([job({ mine: false })]), null, "another owner's export");
  assert.equal(exportToAnnounce([job({ status: "expired" })]), null, "expired");
  assert.equal(exportToAnnounce(null), null);
  // the words are true to each state; "mailed" only when it is
  assert.match(exportWords(job({ email: "sent" })), /mailed/i);
  // designer review of #269 (BIZ-3, UX-10): the owner is told what happened and what to do, never a switch name
  assert.equal(exportWords(job({ email: "not_sent_email_off" })), "Ready. No email was sent. You can open it here, signed in, for 7 days.");
  assert.doesNotMatch(exportWords(job({ email: "not_sent_email_off" })), /switch/i);
  assert.doesNotMatch(exportWords(job({ email: "not_sent_email_off" })), /mailed/i);
  assert.match(exportWords(job({ status: "requested", email: "none" })), /waiting for Zella Voice to approve/i);
});

test("Data management: the owner asks, sees each export's state and opens it; other roles are told only the owner can", () => {
  const card = src("settings/OwnerExport.jsx");
  for (const rpc of ["zella_owner_export_request", "zella_owner_exports", "zella_owner_export_files"]) assert.match(card, new RegExp(rpc));
  assert.match(card, /from\("business-exports"\)\.createSignedUrls/);
  assert.match(card, /w\.role === "owner"/);
  assert.match(card, /Only the owner can ask for a whole business export/);
  assert.match(src("BusinessSettings.jsx"), /<OwnerExport w=\{w\} \/>/);
});

test("the pop-up is in the app shell, closes through the server, and says only what happened", () => {
  const pop = src("settings/ExportMailedNotice.jsx");
  assert.match(pop, /Your export has been mailed\./);
  assert.match(pop, /zella_owner_export_seen/);
  assert.match(pop, /exportToAnnounce/);
});

test("the Zella Voice admin panel can't ask for an export and the approval shows only who asked and when", () => {
  const panel = src("settings/panels/BusinessExport.jsx");
  assert.doesNotMatch(panel, /export_request/);
  assert.doesNotMatch(panel, /Request export/);
  assert.doesNotMatch(panel, /request_reason/);
  assert.match(panel, /asked_by/);
});

// CodeAnt (PR #269): the pop-up must be able to appear while the app stays open. The app reads the list again while
// the owner's own export is still on its way (asked, approved, being made, or ready with its email not yet out).
test("the list is read again only while the owner's own export is still on its way", async () => {
  const { exportStillComing } = await import("../src/ownerExport.js");
  for (const status of ["requested", "approved", "running"]) assert.equal(exportStillComing([{ mine: true, status }]), true, status);
  assert.equal(exportStillComing([{ mine: true, status: "ready", email: "none", notice_seen: false }]), true);
  assert.equal(exportStillComing([{ mine: true, status: "ready", email: "sent", notice_seen: false }]), false, "announced now");
  assert.equal(exportStillComing([{ mine: true, status: "ready", email: "not_sent_email_off" }]), false);
  assert.equal(exportStillComing([{ mine: false, status: "running" }]), false, "another person's export");
  for (const status of ["failed", "rejected", "expired"]) assert.equal(exportStillComing([{ mine: true, status }]), false, status);
  assert.equal(exportStillComing(null), false);
});

// CodeAnt (PR #269): the Data management list reads again while the owner's export is on its way (asked, approved,
// being made), so it doesn't stay stale on an open page and the ready download appears
test("the owner's export list reads again every 30 seconds while an export is on its way, only when the page is visible", () => {
  const s = src("settings/OwnerExport.jsx");
  assert.match(s, /useEffect\(\(\) => \{\s*if \(!open\) return undefined;[\s\S]*?visibilityState === "visible"[\s\S]*?state\.reload\(\)[\s\S]*?30_000/);
});

// Designer review of #269 (must 1, UX-10): rpc() throws friendly words, so the error code is kept on the error and the
// two export codes get their own words; any other error keeps its friendly words.
test("an expired or already open export gets its own words, from the error code, not the friendly text", async () => {
  const { exportErrorWords } = await import("../src/ownerExport.js");
  const err = (code) => Object.assign(new Error(`That didn't work. Try again, or contact Zella Voice support if it keeps happening. Reference: ${code}.`), { code });
  assert.equal(exportErrorWords(err("EXPIRED")), "This export's 7 days are over. Ask for a new one.");
  assert.equal(exportErrorWords(err("EXPORT_OPEN")), "An export is already on its way.");
  assert.equal(exportErrorWords(err("OTHER")), err("OTHER").message);
  assert.equal(exportErrorWords(new Error("Couldn't reach Zella Voice.")), "Couldn't reach Zella Voice.");
  const card = src("settings/OwnerExport.jsx");
  assert.match(card, /code: String\(error\.message \?\? ""\)\.trim\(\)/);
  assert.equal((card.match(/exportErrorWords\(err\)/g) ?? []).length, 2);
  assert.doesNotMatch(card, /err\.message === "/);
});

// CodeAnt nitpick on #269: another owner's export doesn't carry its address (email_to is hidden), so its words never
// say it went to "you" or that it opens here
test("another owner's ready export says it was mailed to the owner who asked, not to you", async () => {
  const { exportWords } = await import("../src/ownerExport.js");
  const other = { status: "ready", mine: false, email: "sent", email_to: null, can_open: false };
  assert.equal(exportWords(other), "Ready. A link that downloads it for 7 days was mailed to the owner who asked for it.");
  assert.match(exportWords({ ...other, mine: true, email_to: "owner@example.com" }), /mailed to owner@example\.com\. You can also open it here\./);
});

// CodeAnt nitpicks on #269: closing the pop-up is cleared only once the server recorded it; a failure keeps it open
// with words to try again (UX-2). An export asked for while the app is open starts the pop-up's reading again.
test("the pop-up closes only after the server recorded it, and wakes when an export is asked for", () => {
  const pop = src("settings/ExportMailedNotice.jsx");
  assert.match(pop, /const \{ error \} = await supabase\.rpc\("zella_owner_export_seen"/);
  assert.match(pop, /if \(error\) \{ setFailed\(true\); return; \}/);
  assert.match(pop, /That didn't save, so this message may show again\. Try OK again\./);
  assert.match(pop, /addEventListener\("zella:export-asked"/);
  assert.match(src("settings/OwnerExport.jsx"), /dispatchEvent\(new Event\("zella:export-asked"\)\)/);
});

// CodeAnt (#269): after one notice is closed, the list is read again, so a second export of the same owner that is
// waiting for its notice shows without a reload
test("closing the pop-up reads the list again for the next export to announce", () => {
  const pop = src("settings/ExportMailedNotice.jsx");
  assert.match(pop, /readRef\.current = read;/);
  assert.match(pop, /setJob\(null\);\s*readRef\.current\?\.\(\);/);
});

// CodeAnt P2 (#269): opening the export signed in shows the files only when every file got a link; a partial result
// is an error (as the public link page already treats it), never a shorter list that looks complete (UX-1)
test("the signed-in export opens only when every file got a link", async () => {
  const { signedLinks } = await import("../src/ownerExport.js");
  const paths = ["j1/manifest.json", "j1/tables/calls/0001.json"];
  const both = [{ path: paths[0], signedUrl: "https://s/1" }, { path: paths[1], signedUrl: "https://s/2" }];
  assert.deepEqual(signedLinks(paths, both), both);
  assert.equal(signedLinks(paths, [both[0]]), null, "a file missing from the answer");
  assert.equal(signedLinks(paths, [both[0], { path: paths[1], signedUrl: null, error: "not found" }]), null, "a file not signed");
  assert.equal(signedLinks(paths, null), null);
  assert.match(src("settings/OwnerExport.jsx"), /signedLinks\(f\.paths, data\)/);
});
