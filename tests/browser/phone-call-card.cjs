// Phone call card and the emergency check notice (owner, 4 Dec 2026; D-82, UX-1, UX-10, UX-13, UX-19, UX-21, BRD-4),
// in a real browser against the local stand in over an ISOLATED test database:
//   1. a hand over says why in words: an emergency says "Emergency reported" with a next step, in the danger tone, at
//      the top of the card; other reasons come from one label map; a code is never shown raw;
//   2. under 640 wide "Call back" is one full width primary button pinned to the bottom of the sheet (48px or more),
//      with Create lead and Schedule callback as secondary actions in the card; from 640 up nothing moves;
//   3. the call's facts carry visible labels (Result, Handled by, Length, Outcome);
//   4. Settings: when the server can't say how emergencies are handled, a notice box says so, that nothing changed,
//      and Try again asks the server again (checking, still failing, then answered).
// At 1280 and 360 wide (and 700 for the sheet without the pinned button), no sideways page scroll, screenshots at
// deviceScaleFactor 2 in SHOTS. Nothing is sent: no email, text or call.
// Needs: sql/zella_tool_policy_shared.sql and sql/zella_emergency_alert_email.sql in the test database, the stand in
// (local-backend.mjs, ZDB=<db>) and the built app (README).   Usage: ZDB=<db> SHOTS=<folder> node tests/browser/phone-call-card.cjs
const path = require("path");
const fs = require("fs");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "phone-call-card");
fs.mkdirSync(SHOTS, { recursive: true });
const B = "0fc00000-0000-0000-0000-00000000000b", OWNER = "0fc00000-0000-0000-0000-000000000001", AGENT = "0fc00000-0000-0000-0000-0000000000a1";
const EMAIL = "owner-callcard@example.com";

function fixtures() {
  k.sql(`delete from public.platform_emails where business_id = '${B}'; delete from public.staff_notifications where business_id = '${B}';
    delete from public.callbacks where business_id = '${B}'; delete from public.call_messages where business_id = '${B}';
    delete from public.calls where business_id = '${B}';
    delete from public.agent_config_versions where agent_id = '${AGENT}'; delete from public.ai_agent_configs where agent_id = '${AGENT}';
    delete from public.business_modules where business_id = '${B}'; delete from public.ai_agents where id = '${AGENT}';
    delete from public.business_members where business_id = '${B}'; delete from public.businesses where id = '${B}';
    delete from auth.users where id = '${OWNER}';
    insert into auth.users (id, email, email_confirmed_at) values ('${OWNER}', '${EMAIL}', now());
    insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
      select '${B}', 'Call Card Test Plumbing', id, 'America/Chicago', true, 'active' from public.industries order by name limit 1;
    insert into public.business_members (business_id, user_id, role, status, sms_alerts) values ('${B}', '${OWNER}', 'owner', 'active', false);
    insert into public.business_modules (business_id, module_id, enabled) select '${B}', im.id, true from public.industry_modules im
      join public.businesses b on b.industry_id = im.industry_id and b.id = '${B}' where im.is_active;
    insert into public.ai_agents (id, business_id, name, agent_type, is_default) values ('${AGENT}', '${B}', 'Ava', 'receptionist', true);
    insert into public.ai_agent_configs (agent_id, business_id, system_prompt, escalation_rules)
      values ('${AGENT}', '${B}', 'You answer for Call Card Test Plumbing.', '{"transfer_enabled": true, "transfer_number": "+15555550190"}');
    insert into public.calls (business_id, direction, status, external_call_id, from_number, ai_handled, needs_human, escalation_reason, escalated_at, duration_seconds, outcome)
      values ('${B}', 'inbound', 'answered', 'zt-cc-emergency', '+15555550151', true, true, 'emergency', now(), null, null),
             ('${B}', 'inbound', 'answered', 'zt-cc-person', '+15555550152', true, true, 'asked_for_person', now(), 95, null),
             ('${B}', 'inbound', 'answered', 'zt-cc-unknown', '+15555550153', true, true, 'new_reason_code', now(), 40, null),
             ('${B}', 'inbound', 'answered', 'zt-cc-plain', '+15555550154', false, false, null, null, 125, 'booked');`);
  const id = (x) => k.sql(`select id from public.calls where external_call_id = '${x}'`);
  return { emergency: id("zt-cc-emergency"), person: id("zt-cc-person"), unknown: id("zt-cc-unknown"), plain: id("zt-cc-plain") };
}

const shot = (p, name) => p.screenshot({ path: path.join(SHOTS, `${name}.png`), fullPage: false });
const noSideways = (p) => p.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1);
// the call card itself (on a phone the side panel is a dialog too, so it is left out)
const CARD = '[role="dialog"]:has(.ba-modal-body)';
const dialogText = async (p) => (await p.locator(CARD).allInnerTexts().catch(() => [])).join("\n");

async function openCall(browser, id, width, { route } = {}) {
  const ctx = await k.context(browser, width, 900, 2);
  if (route === "hold") await ctx.route("**/rest/v1/rpc/zella_call_alert_email*", () => new Promise(() => {}));
  if (route === "fail") await ctx.route("**/rest/v1/rpc/zella_call_alert_email*", (r) => r.fulfill({ status: 503, contentType: "application/json", body: '{"message":"unavailable"}' }));
  const p = await k.page(ctx);
  await k.signIn(p, EMAIL, "/app");
  await p.goto(`${k.APP}/app/calls?business=${B}&call=${id}`);
  await p.locator(CARD).first().waitFor();
  await p.locator(CARD).getByText(/Result/).first().waitFor({ timeout: 10000 }).catch(() => {});
  return { ctx, p };
}

// the facts row: label and value pairs as the page shows them
const facts = (p) => p.locator(`${CARD} .ba-call-facts > div`).evaluateAll((rows) => rows.map((r) => [r.querySelector("dt")?.innerText.trim(), r.querySelector("dd")?.innerText.trim()]));

async function callChecks(browser, ids) {
  for (const w of [360, 1280]) {
    // 1. an emergency: first thing in the card, danger tone, a next step, no raw code
    {
      const { ctx, p } = await openCall(browser, ids.emergency, w);
      const tag = `emergency ${w}`;
      const first = p.locator(`${CARD} .ba-modal-body > *`).first();
      const firstText = (await first.innerText().catch(() => "")).trim();
      k.check(`${tag}: the card starts with "Emergency reported" and a next step`, /^Emergency reported\.?\s*\n?\s*Call the caller back now/.test(firstText), firstText.slice(0, 160));
      k.check(`${tag}: in the danger tone`, await first.evaluate((el) => el.classList.contains("ba-banner") && el.classList.contains("alert")).catch(() => false));
      const t = await dialogText(p);
      k.check(`${tag}: no raw reason code ("emergency" on its own, "Needs a person. emergency")`, !/(^|[\s.])emergency($|[\s.])/.test(t) && !t.includes("Needs a person. emergency"), t.slice(0, 300).replace(/\n/g, " | "));
      k.check(`${tag}: no sideways page scroll`, await noSideways(p));
      await shot(p, `call-emergency-${w}`);
      // 2. the primary action
      const callBack = p.locator(CARD).getByRole("link", { name: "Call back" });
      k.check(`${tag}: exactly one Call back`, (await callBack.count()) === 1, String(await callBack.count()));
      const box = await callBack.first().boundingBox();
      const pinned = await callBack.first().evaluate((el) => Boolean(el.closest(".pn-sheet-foot")));
      const primary = await callBack.first().evaluate((el) => el.classList.contains("primary"));
      k.check(`${tag}: Call back dials the caller`, (await callBack.first().getAttribute("href")) === "tel:+15555550151");
      if (w === 360) {
        k.check(`${tag}: Call back is pinned to the bottom of the sheet`, pinned);
        k.check(`${tag}: Call back is the primary button`, primary);
        k.check(`${tag}: Call back is full width (16px sides)`, box && box.width >= 360 - 32 - 2, JSON.stringify(box));
        k.check(`${tag}: Call back is at least 48px tall (--zella-tap-primary)`, box && box.height >= 48, JSON.stringify(box));
        k.check(`${tag}: Call back is within thumb reach without scrolling (bottom of the screen)`, box && box.y + box.height <= 900 && box.y >= 900 - 140, JSON.stringify(box));
        for (const name of ["Create lead", "Schedule callback"]) {
          const b = await p.locator(CARD).getByRole("button", { name }).first().boundingBox();
          k.check(`${tag}: ${name} stays as a secondary action, at least 44px tall`, b && b.height >= 44, JSON.stringify(b));
        }
        // the sheet scrolls, Call back stays where it is
        await p.locator(CARD).getByText("Outcome and owner").first().scrollIntoViewIfNeeded().catch(() => {});
        const after = await callBack.first().boundingBox();
        k.check(`${tag}: Call back stays pinned while the sheet scrolls`, after && box && Math.abs(after.y - box.y) < 2, JSON.stringify(after));
        await shot(p, `call-emergency-scrolled-${w}`);
      } else {
        k.check(`${tag}: desktop keeps Call back in the card's action row, as before`, !pinned && !primary && box && box.width < 300, JSON.stringify(box));
      }
      k.check(`${tag}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
      await ctx.close();
    }
    // other reasons: words from the one label map
    for (const [key, want] of [["person", "The caller asked for a person."], ["unknown", "The AI receptionist handed this call over."]]) {
      const { ctx, p } = await openCall(browser, ids[key], w);
      const tag = `${key} reason ${w}`;
      const first = (await p.locator(`${CARD} .ba-modal-body > *`).first().innerText().catch(() => "")).trim();
      k.check(`${tag}: says "Needs a person." and "${want}"`, first.startsWith("Needs a person.") && first.includes(want), first);
      const t = await dialogText(p);
      // (icon names such as person_add are the icon font's words, not shown as text, so only the codes are looked for)
      k.check(`${tag}: no reason code anywhere`, !/asked_for_person|new_reason_code/.test(t) && !first.includes("_"), t.slice(0, 200).replace(/\n/g, " | "));
      k.check(`${tag}: no "Emergency reported"`, !t.includes("Emergency reported"));
      k.check(`${tag}: no sideways page scroll`, await noSideways(p));
      await shot(p, `call-reason-${key}-${w}`);
      await ctx.close();
    }
    // 3. labelled facts
    {
      const { ctx, p } = await openCall(browser, ids.emergency, w);
      const f = await facts(p);
      k.check(`facts ${w}: Result, Handled by and Length are labelled`, JSON.stringify(f) === JSON.stringify([["Result", "Answered"], ["Handled by", "AI receptionist"], ["Length", "None"]]), JSON.stringify(f));
      await ctx.close();
    }
    {
      const { ctx, p } = await openCall(browser, ids.plain, w);
      const f = await facts(p);
      k.check(`facts ${w}: a team call with an outcome`, JSON.stringify(f) === JSON.stringify([["Result", "Answered"], ["Handled by", "Team"], ["Length", "2:05"], ["Outcome", "Booked"]]), JSON.stringify(f));
      k.check(`facts ${w}: no hand over banner on a call that wasn't handed over`, !(await dialogText(p)).includes("Needs a person."));
      await shot(p, `call-facts-${w}`);
      await ctx.close();
    }
    // the emergency email's loading and error states in the new card
    for (const route of ["hold", "fail"]) {
      const { ctx, p } = await openCall(browser, ids.emergency, w, { route });
      const want = route === "hold" ? "Checking the emergency email…" : "Couldn't check the emergency email.";
      await p.locator(CARD).getByText(want, { exact: false }).first().waitFor({ timeout: 10000 }).catch(() => {});
      const t = await dialogText(p);
      k.check(`email ${route === "hold" ? "loading" : "error"} ${w}: "${want}" under the emergency banner`, t.includes(want) && t.indexOf("Emergency reported") < t.indexOf(want), t.slice(0, 300).replace(/\n/g, " | "));
      k.check(`email ${route} ${w}: no sideways page scroll`, await noSideways(p));
      await shot(p, `call-email-${route === "hold" ? "loading" : "error"}-${w}`);
      await ctx.close();
    }
  }
  // from 640 wide up the sheet keeps Call back in the card (only phones under 640 pin it)
  {
    const { ctx, p } = await openCall(browser, ids.emergency, 700);
    const callBack = p.locator(CARD).getByRole("link", { name: "Call back" });
    k.check("700 wide: Call back is not pinned", (await callBack.count()) === 1 && !(await callBack.first().evaluate((el) => Boolean(el.closest(".pn-sheet-foot")))));
    await shot(p, "call-emergency-700");
    await ctx.close();
  }
}

// 5. Opening the call pop-up draws no focus ring on the sheet or dialog (owner, 4 Dec 2026; UX-17): not on its edges,
//    not on the handle strip or pill, not on the close button, whether it opens from a link or a click on the row. Focus
//    still moves into the dialog, and the keyboard still gets a clear ring on the control it reaches with Tab.
const ringsIn = (p) => p.evaluate((sel) => {
  const dlg = document.querySelector(sel);
  if (!dlg) return { error: "no dialog" };
  const ring = (el, pseudo) => {
    const c = getComputedStyle(el, pseudo);
    const outline = c.outlineStyle !== "none" && parseFloat(c.outlineWidth) > 0;
    const shadow = /0px 0px 0px [1-9]/.test(c.boxShadow);   // a ring is a spread shadow with no offset or blur
    return outline || shadow ? `${pseudo ?? ""}${el.tagName.toLowerCase()}.${String(el.className).split(" ")[0]} outline=${c.outlineStyle} ${c.outlineWidth} shadow=${c.boxShadow}` : null;
  };
  const found = [];
  for (const el of [dlg, ...dlg.querySelectorAll("*")]) {
    const r = ring(el); if (r) found.push(r);
    if (el.classList.contains("pn-grab")) { const b = ring(el, "::before"); if (b) found.push(b); }
  }
  const a = document.activeElement;
  return { found, focusInside: dlg === a || dlg.contains(a), active: a ? `${a.tagName.toLowerCase()}.${a.className}` : "" };
}, CARD);

async function focusChecks(browser, ids) {
  for (const w of [360, 1280]) {
    for (const how of ["link", "click"]) {
      const tag = `open by ${how} ${w}`;
      const ctx = await k.context(browser, w, 900, 2);
      const p = await k.page(ctx);
      await k.signIn(p, EMAIL, "/app");
      if (how === "link") await p.goto(`${k.APP}/app/calls?business=${B}&call=${ids.emergency}`);
      else {
        await p.goto(`${k.APP}/app/calls?business=${B}`);
        const row = p.locator("tr", { hasText: "(555) 555 0151" }).first();
        await row.waitFor();
        await row.click();
      }
      await p.locator(CARD).first().waitFor();
      await p.waitForTimeout(600);   // past the sheet's slide in
      const r = await ringsIn(p);
      k.check(`${tag}: focus moved into the pop-up`, r.focusInside, r.active);
      k.check(`${tag}: no focus ring on the pop-up, its edges, the handle or the close button`, !r.error && r.found.length === 0, JSON.stringify(r.found ?? r.error).slice(0, 300));
      await shot(p, `call-open-${how}-${w}`);
      if (how === "link") {
        // the keyboard: Tab reaches a control and it shows a clear ring
        await p.keyboard.press("Tab");
        const kb = await p.evaluate(() => {
          const a = document.activeElement; const c = getComputedStyle(a);
          return { fv: a.matches(":focus-visible"), ring: (c.outlineStyle !== "none" && parseFloat(c.outlineWidth) > 0) || /0px 0px 0px [1-9]/.test(c.boxShadow), el: `${a.tagName.toLowerCase()}.${a.className}`, label: a.getAttribute("aria-label") ?? a.innerText?.slice(0, 30) };
        });
        k.check(`keyboard ${w}: Tab reaches a control in the pop-up with a visible focus ring`, kb.fv && kb.ring, JSON.stringify(kb));
        await shot(p, `call-keyboard-focus-${w}`);
      }
      k.check(`${tag}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
      await ctx.close();
    }
  }
}

// 4. Settings > AI receptionist: the emergency check notice
async function settingsChecks(browser) {
  for (const w of [360, 1280]) {
    const tag = `settings ${w}`;
    const ctx = await k.context(browser, w, 900, 2);
    let asked = 0, mode = "hold";
    let release = null;
    await ctx.route("**/rest/v1/rpc/zella_emergencies_always_on*", async (r) => {
      asked++;
      if (mode === "hold") return new Promise((resolve) => { release = () => resolve(r.fulfill({ status: 503, contentType: "application/json", body: '{"message":"unavailable"}' })); });
      if (mode === "slowfail") { await new Promise((res) => setTimeout(res, 1500)); return r.fulfill({ status: 503, contentType: "application/json", body: '{"message":"unavailable"}' }); }
      return r.fallback();
    });
    const p = await k.page(ctx);
    await k.signIn(p, EMAIL, "/app");
    await p.goto(k.APP + "/app/settings/receptionist/voice");
    await p.getByRole("button", { name: "Save and check" }).waitFor();
    // loading: still asking
    await p.getByText("Checking how emergencies are handled…").waitFor({ timeout: 10000 }).catch(() => {});
    k.check(`${tag}: loading says it is checking`, (await p.getByText("Checking how emergencies are handled…").count()) === 1);
    await p.getByText("Checking how emergencies are handled…").scrollIntoViewIfNeeded().catch(() => {});
    await shot(p, `settings-loading-${w}`);
    // error: the notice box
    release?.(); mode = "slowfail";
    const notice = p.locator(".ba-banner", { hasText: "Couldn't check how emergencies are handled" });
    await notice.waitFor({ timeout: 10000 }).catch(() => {});
    const text = (await notice.innerText().catch(() => "")).replace(/\s+/g, " ");
    k.check(`${tag}: a notice box says what happened and that nothing changed`, /Couldn't check how emergencies are handled/.test(text) && /couldn't be checked right now/.test(text) && /Nothing was changed\./.test(text), text);
    k.check(`${tag}: the notice is announced (role status)`, (await notice.getAttribute("role", { timeout: 3000 }).catch(() => null)) === "status");
    k.check(`${tag}: no small gray helper text for it any more`, (await p.locator("p.ba-muted", { hasText: "couldn't be checked" }).count()) === 0);
    const retry = notice.getByRole("button", { name: "Try again" });
    const rb = await retry.boundingBox();
    k.check(`${tag}: Try again is there${w === 360 ? ", at least 44px tall" : ""}`, rb && (w !== 360 || rb.height >= 44), JSON.stringify(rb));
    k.check(`${tag}: no sideways page scroll`, await noSideways(p));
    await notice.scrollIntoViewIfNeeded();
    await shot(p, `settings-retry-notice-${w}`);
    // try again, still failing: checking, then says it tried
    const before = asked;
    await retry.click();
    const busy = notice.getByRole("button", { name: "Checking…" });
    await busy.waitFor({ timeout: 3000 }).catch(() => {});
    k.check(`${tag}: while asking again the button says Checking and can't be pressed`, (await busy.count()) === 1 && (await busy.isDisabled()));
    await shot(p, `settings-retry-checking-${w}`);
    await notice.getByRole("button", { name: "Try again" }).waitFor({ timeout: 10000 }).catch(() => {});
    const still = (await notice.innerText().catch(() => "")).replace(/\s+/g, " ");
    k.check(`${tag}: Try again asked the server again`, asked === before + 1, `${before} -> ${asked}`);
    k.check(`${tag}: still failing: says it tried again, nothing changed`, /Tried again just now/.test(still) && /Nothing was changed\./.test(still), still);
    await shot(p, `settings-retry-still-${w}`);
    // try again, the server answers: the notice goes and the real answer shows
    mode = "pass";
    await notice.getByRole("button", { name: "Try again" }).click();
    await p.getByText("Emergencies are always treated as urgent", { exact: false }).waitFor({ timeout: 10000 }).catch(() => {});
    k.check(`${tag}: once the server answers the notice goes and its answer shows`, (await notice.count()) === 0 && (await p.getByText("Emergencies are always treated as urgent", { exact: false }).count()) === 1);
    await p.getByText("Emergencies are always treated as urgent", { exact: false }).scrollIntoViewIfNeeded().catch(() => {});
    await shot(p, `settings-retry-recovered-${w}`);
    k.check(`${tag}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await ctx.close();
  }
}

(async () => {
  k.guard();
  if (k.sql("select (to_regprocedure('public.zella_emergencies_always_on()') is not null and to_regprocedure('public.zella_call_alert_email(uuid)') is not null)::text") !== "true") {
    throw new Error("apply sql/zella_tool_policy_shared.sql and sql/zella_emergency_alert_email.sql to the test database first");
  }
  const browser = await k.chromium.launch();
  try {
    const ids = fixtures();
    await callChecks(browser, ids);
    await focusChecks(browser, ids);
    await settingsChecks(browser);
  } finally {
    await browser.close();
  }
  console.log(`\n${k.failures() === 0 ? "ALL PASSED" : k.failures() + " FAILED"}. Screenshots: ${SHOTS}`);
  process.exit(k.failures() ? 1 : 0);
})();
