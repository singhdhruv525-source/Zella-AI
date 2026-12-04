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
  assert.match(exportWords(job({ email: "not_sent_email_off" })), /email is switched off/i);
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
