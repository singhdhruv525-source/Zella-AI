// Retention periods the screens state (owner decisions of 13 Dec 2026, D-291; ZELLA_VOICE_RULES.md PRV-4):
// a canceled business's records are kept 30 days, call recordings 30 days, call transcripts 90 days. The database
// decides them (sql/zella_retention_30_days.sql); these screens only say them, so they must say the same (NN-11).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const settings = readFileSync(new URL("../src/BusinessSettings.jsx", import.meta.url), "utf8");
const retention = readFileSync(new URL("../src/settings/panels/DataRetention.jsx", import.meta.url), "utf8");

test("canceling says records are kept 30 days", () => {
  assert.match(settings, /Your records are kept for 30 days afterwards so you can export them or come back\./);
  // nothing is promised to be removed at 30 days: deletion still needs legal approval and the purge switch (NN-11, #813)
  assert.match(settings, /\["If you cancel", "Records kept 30 days after you cancel, then scheduled for deletion\."\]/);
  assert.doesNotMatch(settings, /then the Zella Voice team removes them/);
});

test("recordings are kept 30 days and transcripts 90 days, said separately", () => {
  // the business's own period (zella_recording_period_days): 30 days, Apex 90, Custom and longer storage 1 year; past it
  // the CRM no longer offers the recording, and Vapi's copy goes with ours (owner, 13 Dec 2026, D-291; #813)
  assert.match(settings, /\["Call recordings", "Kept 30 days after the call, or longer if your plan or add-on keeps them \(90 days on Apex, 1 year on Custom or with longer storage\)\. After that you can no longer play them here, and they are deleted from Zella Voice and from our phone provider once Zella Voice switches automatic deletion on \(after legal review\)"\]/);
  assert.match(settings, /\["Call transcripts", "Kept 90 days after the call, then deleted automatically once Zella Voice switches automatic deletion on \(after legal review\)"\]/);
});

test("the purge switch states the periods the policies hold now, not fixed numbers (CodeAnt on #813)", () => {
  // the owners can change a period after legal review, so the confirmation reads it from the loaded policies
  assert.match(retention, /const kept = \(c\) => \{ const p = o\.policies\.find\(\(x\) => x\.data_class === c\); return p \? periodWords\(p\.days\) : "their set period"; \};/);
  assert.match(retention, /remove recordings past \$\{kept\("call_recordings"\)\} \(or a business's longer plan or add-on period, then the call's copy at Vapi too\) and transcripts past \$\{kept\("call_transcripts"\)\}/);
  // the Schedule fact names the same periods (review thread 4906029893)
  assert.match(retention, /\["Schedule", `Manual runs: only when people approve them\. Confirmed account deletions, recordings past \$\{kept\("call_recordings"\)\} \(or a business's longer plan or add-on period, then the call's copy at Vapi too\) and transcripts past \$\{kept\("call_transcripts"\)\}: the daily job, once on`\]/);
  assert.doesNotMatch(retention, /remove recordings past 30 days and transcripts past 90 days/);
});

test("no screen still says a canceled business or a recording is kept 90 days", () => {
  assert.doesNotMatch(settings, /kept for 90 days afterwards|Records kept 90 days|"Call recordings and transcripts"/);
  assert.doesNotMatch(retention, /recordings and transcripts past 90 days|90 day removal of recordings and transcripts|recordings past 90 days/);
});
