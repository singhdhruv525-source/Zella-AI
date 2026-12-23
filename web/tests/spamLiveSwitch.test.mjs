// Security and abuse > Automation (owner decision on PR #182, review thread at SecurityAbuse.jsx:603): the Spam
// Response workflow is never switched on from this page. Turning it on is asked for and approved by a second person
// in AI and phone > Switches (sql/zella_live_switches.sql; spam_admin_automation_save refuses it here too, 409), so
// the page links there, only for people who could ask (platform.configure). Switching off stays here.
//   cd web && node --test tests/spamLiveSwitch.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/SecurityAbuse.jsx", import.meta.url), "utf8");

test("no button or pop-up switches on live spam alerts from this page", () => {
  assert.doesNotMatch(src, /save\(\{ live: true \}/);
  assert.doesNotMatch(src, /Switch on live alerts|confirmLive|setConfirmLive/);
});

test("people who could ask get a link to AI and phone > Switches, with the second person's approval in words", () => {
  assert.match(src, /import \{ navigate \} from "\.\/router";/);
  // the kit page (owner approved mock-up, 20 Dec 2026): Switch off stays here, for people who may save; switching on is
  // a link to AI and phone > Switches, never a save
  assert.match(src, /\{canSave && \(info\.live\n\s+\? <Button type="button" variant="outline" className=\{TAP\} disabled=\{busy\} onClick=\{\(\) => save\(\{ live: false \}, "Spam Response switched off\."\)\}>Switch off<\/Button>/);
  assert.match(src, /<a href="\/ai-phone\/switches" onClick=\{\(e\) => \{ e\.preventDefault\(\); navigate\("\/ai-phone\/switches"\); \}\}>Ask to switch on<\/a>/);
  assert.match(src, /Turning this on needs a second person&apos;s approval\. Ask for it in AI and phone &gt; Switches\./);
  assert.doesNotMatch(src, /[–—·]|\be\.g\.|\bZella\b(?! Voice)/);
});
