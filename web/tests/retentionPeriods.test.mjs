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
  assert.match(settings, /\["If you cancel", "Records kept 30 days, then the Zella Voice team removes them"\]/);
});

test("recordings are kept 30 days and transcripts 90 days, said separately", () => {
  assert.match(settings, /\["Call recordings", "Kept 30 days after the call, then deleted automatically once Zella Voice switches automatic deletion on \(after legal review\)"\]/);
  assert.match(settings, /\["Call transcripts", "Kept 90 days after the call, then deleted automatically once Zella Voice switches automatic deletion on \(after legal review\)"\]/);
});

test("the purge switch states the periods the policies hold now, not fixed numbers (CodeAnt on #813)", () => {
  // the owners can change a period after legal review, so the confirmation reads it from the loaded policies
  assert.match(retention, /const kept = \(c\) => \{ const p = o\.policies\.find\(\(x\) => x\.data_class === c\); return p \? periodWords\(p\.days\) : "their set period"; \};/);
  assert.match(retention, /remove recordings past \$\{kept\("call_recordings"\)\} and transcripts past \$\{kept\("call_transcripts"\)\}/);
  assert.doesNotMatch(retention, /remove recordings past 30 days and transcripts past 90 days/);
});

test("no screen still says a canceled business or a recording is kept 90 days", () => {
  assert.doesNotMatch(settings, /kept for 90 days afterwards|Records kept 90 days|"Call recordings and transcripts"/);
  assert.doesNotMatch(retention, /recordings and transcripts past 90 days/);
});
