// PR #235 (owner decisions, 4 Dec 2026; UX-1, NN-11): the receptionist editor and its settings summary say what the
// server does with emergencies, in a real browser against the local stand in over an ISOLATED test database.
//   before sql/zella_tool_policy_shared.sql: the "Treat emergencies as urgent" switch (its saved value is written)
//   after it: "always urgent", and a save leaves the stored emergency_enabled untouched
//   when the server can't be asked: "couldn't be checked", and nothing is written
//   while it is being asked: "checking", and the hand over section says nothing about emergencies
// At 1280 and 360 wide (no sideways page scroll), screenshots at deviceScaleFactor 2. Nothing is sent.
// Needs: the stand in (local-backend.mjs, ZDB=<db>; asked to reload its function list after each schema change) and the
// built app (README). Applies and rolls back the migration on
// that test database itself.   Usage: ZDB=<db> SHOTS=<folder> node tests/browser/receptionist-emergency.cjs
const path = require("path");
const fs = require("fs");
const { execFileSync } = require("child_process");
const k = require("./real-kit.cjs");
const { PSQL_ENV } = require("./isolated-db.cjs");
const REPO = path.join(__dirname, "..", "..");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "receptionist-emergency");
fs.mkdirSync(SHOTS, { recursive: true });
const HOST = process.env.ZPG_HOST ?? "/var/lib/postgresql/zella-sec", PORT = process.env.ZPG_PORT ?? "55433";
const file = (f) => execFileSync("psql", ["-h", HOST, "-p", PORT, "-U", "postgres", "-d", k.DB, "-qtAX", "-v", "ON_ERROR_STOP=1", "-f", path.join(REPO, f)], { env: PSQL_ENV });
const B = "0ee00000-0000-0000-0000-00000000000b", OWNER = "0ee00000-0000-0000-0000-000000000001", AGENT = "0ee00000-0000-0000-0000-0000000000a1";
const EMAIL = "owner-emergency@example.com";

function fixtures() {
  k.sql(`delete from public.agent_config_versions where agent_id = '${AGENT}'; delete from public.ai_agent_configs where agent_id = '${AGENT}';
    delete from public.ai_agents where id = '${AGENT}'; delete from public.business_members where business_id = '${B}'; delete from public.businesses where id = '${B}';
    delete from auth.users where id = '${OWNER}';
    insert into auth.users (id, email, email_confirmed_at) values ('${OWNER}', '${EMAIL}', now());
    insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
      select '${B}', 'Emergency Test Salon', id, 'America/New_York', true, 'active' from public.industries order by name limit 1;
    insert into public.business_members (business_id, user_id, role, status) values ('${B}', '${OWNER}', 'owner', 'active');
    insert into public.ai_agents (id, business_id, name, agent_type, is_default) values ('${AGENT}', '${B}', 'Ava', 'receptionist', true);
    insert into public.ai_agent_configs (agent_id, business_id, system_prompt, escalation_rules)
      values ('${AGENT}', '${B}', 'You answer for Emergency Test Salon.', '{"emergency_enabled": false, "transfer_enabled": true, "transfer_number": "+15555550190"}');`);
}
// the stand in reloads its function list after a migration or rollback, as Supabase does after a schema change
const reloadSchema = async () => {
  const r = await fetch(k.BACKEND + "/rest/v1/__reload_schema", { method: "POST", headers: { authorization: "Bearer sb_secret_local_test_only" }, redirect: "error" });
  if (r.status !== 204) throw new Error(`schema reload refused: ${r.status}`);
};
// the Emergencies line of the settings summary only (its dt and dd), so a word elsewhere on the page never counts
const emergencySummary = (p) => p.locator("dl div").filter({ has: p.locator("dt", { hasText: /^Emergencies$/ }) }).first().locator("dd").innerText().catch(() => "");
const sumOff = (t) => /\bOff\b/.test(t);
const lastDraftFlag = () => k.sql(`select coalesce(config -> 'escalation_rules' ->> 'emergency_enabled', 'absent') from public.agent_config_versions where agent_id = '${AGENT}' order by version desc limit 1`);
const drafts = () => Number(k.sql(`select count(*) from public.agent_config_versions where agent_id = '${AGENT}'`));

async function visit(browser, state, width, { failCheck = false } = {}) {
  const ctx = await k.context(browser, width, 900, 2);
  if (failCheck) await ctx.route("**/rest/v1/rpc/zella_emergencies_always_on*", (r) => r.fulfill({ status: 503, contentType: "application/json", body: '{"message":"unavailable"}' }));
  // loading: the server's answer is held back, so the screens are seen while they ask
  if (state === "loading") await ctx.route("**/rest/v1/rpc/zella_emergencies_always_on*", () => new Promise(() => {}));
  const p = await k.page(ctx);
  await k.signIn(p, EMAIL, "/app");
  const tag = `${state} ${width}`;
  const noSideways = async (where) => k.check(`${tag}: ${where} has no sideways page scroll`,
    await p.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1));

  // the settings summary
  await p.goto(k.APP + "/app/settings/receptionist/escalation");
  await p.getByText("Emergencies", { exact: true }).first().waitFor();
  if (state !== "loading") await p.waitForFunction(() => !document.body.innerText.includes("Checking…"), null, { timeout: 15000 }).catch(() => {});
  const summary = await emergencySummary(p);
  const want = { setting: "Off", always: "Always on: flags the call, alerts the owners at once, creates an urgent callback", unknown: "Couldn't be checked right now. Try again later.", loading: "Checking…" }[state];
  k.check(`${tag}: the summary says "${want}"`, state === "setting" ? sumOff(summary) : summary.includes(want), summary.slice(0, 300));
  if (state !== "always") k.check(`${tag}: the summary never promises "always on"`, !summary.includes("Always on"));
  await noSideways("the summary");
  await p.screenshot({ path: path.join(SHOTS, `summary-${state}-${width}.png`), fullPage: true });

  // the editor
  await p.goto(k.APP + "/app/settings/receptionist/voice");
  await p.getByRole("button", { name: "Save and check" }).waitFor();
  if (state !== "loading") await p.waitForFunction(() => !document.body.innerText.includes("Checking how emergencies are handled"), null, { timeout: 15000 }).catch(() => {});
  const box = p.getByLabel("Treat emergencies as urgent (flag the call and alert the owners at once)");
  const text = await p.locator("body").innerText();
  if (state === "setting") {
    k.check(`${tag}: the switch is shown with the stored value (off)`, (await box.count()) === 1 && !(await box.isChecked()));
    k.check(`${tag}: no "always urgent" promise`, !text.includes("Emergencies are always treated as urgent"));
  } else if (state === "always") {
    k.check(`${tag}: "always urgent" is shown and the switch isn't`, text.includes("Emergencies are always treated as urgent: the call is flagged and the owners are alerted at once.") && (await box.count()) === 0);
  } else if (state === "loading") {
    k.check(`${tag}: "checking" is shown, no switch and no promise`, text.includes("Checking how emergencies are handled…") && (await box.count()) === 0 && !text.includes("Emergencies are always treated as urgent"));
  } else {
    k.check(`${tag}: "couldn't be checked" is shown, no switch and no promise`, text.includes("couldn't be checked right now") && (await box.count()) === 0 && !text.includes("Emergencies are always treated as urgent"));
  }
  // the hand over section points at the switch only while it is shown (UX-1)
  const handover = await p.locator("fieldset").filter({ hasText: "Pass a call to a person only when" }).innerText().catch(() => "");
  const wantNote = { setting: "Emergencies follow the setting above.", always: "Emergencies are always passed on as urgent." }[state];
  k.check(`${tag}: the hand over section ${wantNote ? `says "${wantNote}"` : "says nothing about emergencies"}`,
    handover.includes("Zella Voice checks this on every call") && (wantNote ? handover.includes(wantNote) : !/Emergencies/.test(handover)), handover.slice(0, 200));
  await noSideways("the editor");
  await box.first().scrollIntoViewIfNeeded().catch(() => {});
  await p.getByText(/Emergencies are always|couldn't be checked|Treat emergencies as urgent/).first().scrollIntoViewIfNeeded().catch(() => {});
  await p.screenshot({ path: path.join(SHOTS, `editor-${state}-${width}.png`), fullPage: false });

  await p.locator("fieldset").filter({ hasText: "Pass a call to a person only when" }).scrollIntoViewIfNeeded().catch(() => {});
  await p.screenshot({ path: path.join(SHOTS, `handover-${state}-${width}.png`), fullPage: false });

  // what a save writes (once per state, at the wide size; not while the server is still being asked)
  if (width === 1280 && state !== "loading") {
    const before = drafts();
    await p.getByRole("button", { name: "Save and check" }).click();
    await p.waitForFunction((n) => true, before);
    for (let i = 0; i < 40 && drafts() === before; i++) await p.waitForTimeout(250);
    k.check(`${tag}: a save made a draft`, drafts() === before + 1);
    const flag = lastDraftFlag();
    // setting: the switch's value is written; always and unknown: the stored value passes through untouched
    k.check(`${tag}: the saved emergency setting is ${state === "setting" ? "the switch's (false)" : "the stored one, untouched (false)"}`, flag === "false", flag);
    if (state === "setting") {
      // ticking the switch and saving writes true
      await box.check();
      const n = drafts();
      await p.getByRole("button", { name: "Save and check" }).click();
      for (let i = 0; i < 40 && drafts() === n; i++) await p.waitForTimeout(250);
      k.check(`${tag}: ticking the switch and saving writes true`, drafts() === n + 1 && lastDraftFlag() === "true", lastDraftFlag());
    }
  }
  k.check(`${tag}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
  await ctx.close();
}

// A screen opened before the migration and left open across it: the save asks the server again and never writes the
// setting it no longer uses; a summary left open catches up when the window comes back into view.
// UX-1: the owner changed the emergency switch, and the check right before saving fails: nothing is saved and a retry
// error says so; the change is kept, and once the check answers again the same save writes it
async function failedCheckAtSave(browser) {
  const ctx = await k.context(browser, 1280, 900, 2);
  const p = await k.page(ctx);
  await k.signIn(p, EMAIL, "/app");
  await p.goto(k.APP + "/app/settings/receptionist/voice");
  const box = p.getByLabel("Treat emergencies as urgent (flag the call and alert the owners at once)");
  await box.waitFor();
  const was = await box.isChecked();
  await box.setChecked(!was);   // a change from what the editor loaded
  await ctx.route("**/rest/v1/rpc/zella_emergencies_always_on*", (r) => r.fulfill({ status: 503, contentType: "application/json", body: '{"message":"unavailable"}' }));
  const n = drafts();
  await p.getByRole("button", { name: "Save and check" }).click();
  await p.getByText("Couldn't check how emergencies are handled", { exact: false }).waitFor({ timeout: 10000 }).catch(() => {});
  const text = await p.locator("body").innerText();
  k.check("failed check at save: nothing is saved", drafts() === n);
  k.check("failed check at save: a retry error says nothing was saved", text.includes("Couldn't check how emergencies are handled, so nothing was saved. Try again."), text.slice(0, 200));
  k.check("failed check at save: never \"Checked and ready\"", !text.includes("Checked and ready"));
  // while the server can't be asked the switch isn't shown (UX-1); the change is kept, and the retry below writes it
  k.check("failed check at save: the switch isn't shown while the server can't be asked", (await box.count()) === 0);
  await p.screenshot({ path: path.join(SHOTS, "editor-failed-check-at-save-1280.png") });
  await ctx.unroute("**/rest/v1/rpc/zella_emergencies_always_on*");
  await p.getByRole("button", { name: "Save and check" }).click();
  for (let i = 0; i < 40 && drafts() === n; i++) await p.waitForTimeout(250);
  k.check("failed check at save: once the check answers, the same save writes the change", drafts() === n + 1 && lastDraftFlag() === String(!was), lastDraftFlag());
  k.check("failed check at save: no page errors", p.errors.length === 0, p.errors.join(" | "));
  await ctx.close();
}

async function openAcrossTheMigration(browser) {
  const ctx = await k.context(browser, 1280, 900, 2);
  const p = await k.page(ctx);
  await k.signIn(p, EMAIL, "/app");
  await p.goto(k.APP + "/app/settings/receptionist/voice");
  const box = p.getByLabel("Treat emergencies as urgent (flag the call and alert the owners at once)");
  await box.waitFor();
  await box.check();   // ticked on the old screen
  file("sql/zella_tool_policy_shared.sql"); await reloadSchema();
  const n = drafts();
  await p.getByRole("button", { name: "Save and check" }).click();
  for (let i = 0; i < 40 && drafts() === n; i++) await p.waitForTimeout(250);
  k.check("open across the migration: the save made a draft", drafts() === n + 1);
  k.check("open across the migration: the save left the stored emergency setting untouched (false)", lastDraftFlag() === "false", lastDraftFlag());
  await p.getByText("Emergencies are always treated as urgent: the call is flagged and the owners are alerted at once.").waitFor({ timeout: 10000 }).catch(() => {});
  k.check("open across the migration: after the save the screen says always urgent and hides the switch",
    (await p.getByText("Emergencies are always treated as urgent").count()) === 1 && (await box.count()) === 0);
  await p.screenshot({ path: path.join(SHOTS, "editor-open-across-migration-1280.png") });
  file("sql/rollback/zella_tool_policy_shared_rollback.sql"); await reloadSchema();

  // the summary, open before the migration, catches up when the window comes back (asked at most every 30 seconds)
  await p.goto(k.APP + "/app/settings/receptionist/escalation");
  await p.getByText("Emergencies", { exact: true }).first().waitFor();
  await p.waitForFunction(() => !document.body.innerText.includes("Checking…"), null, { timeout: 15000 }).catch(() => {});
  k.check("summary open across the migration: says Off first", sumOff(await emergencySummary(p)), await emergencySummary(p));
  file("sql/zella_tool_policy_shared.sql"); await reloadSchema();
  await p.waitForTimeout(31000);
  await p.evaluate(() => window.dispatchEvent(new Event("focus")));
  await p.getByText("Always on: flags the call", { exact: false }).waitFor({ timeout: 10000 }).catch(() => {});
  k.check("summary open across the migration: after the window comes back it says Always on", (await emergencySummary(p)).includes("Always on: flags the call"));
  // rolled back, and the window comes back within 30 seconds of that last check: the check is not dropped, it runs
  // once the 30 seconds end, without the window having to come back again
  file("sql/rollback/zella_tool_policy_shared_rollback.sql"); await reloadSchema();
  await p.evaluate(() => window.dispatchEvent(new Event("focus")));
  await p.waitForTimeout(33000);
  const back = await emergencySummary(p);
  k.check("summary open across the rollback: coming back within 30 seconds still catches up (says Off, not Always on)",
    !back.includes("Always on") && sumOff(back), back);
  k.check("open across the migration: no page errors", p.errors.length === 0, p.errors.join(" | "));
  await ctx.close();
}

(async () => {
  k.guard();
  const browser = await k.chromium.launch();
  // a run that stopped half way may have left the migration applied: start from the state before it (the rollback
  // changes nothing when the migration isn't applied)
  if (k.sql("select to_regprocedure('public.zella_emergencies_always_on()') is not null") === "t") {
    file("sql/rollback/zella_tool_policy_shared_rollback.sql"); await reloadSchema();
  }
  try {
    fixtures();
    for (const w of [1280, 360]) await visit(browser, "setting", w);
    await failedCheckAtSave(browser);
    fixtures();   // the stored setting back to off for the cases below
    for (const w of [1280, 360]) await visit(browser, "loading", w);
    await openAcrossTheMigration(browser);
    file("sql/zella_tool_policy_shared.sql"); await reloadSchema();
    for (const w of [1280, 360]) await visit(browser, "always", w);
    for (const w of [1280, 360]) await visit(browser, "unknown", w, { failCheck: true });
    file("sql/rollback/zella_tool_policy_shared_rollback.sql"); await reloadSchema();
    await visit(browser, "setting", 1280);   // after the rollback the switch is back, as the server decides again
  } finally {
    // best effort: never leave the test database migrated, and never hide the original error
    try { file("sql/rollback/zella_tool_policy_shared_rollback.sql"); await reloadSchema(); } catch (e) { console.log(`cleanup: rollback failed: ${e.message}`); }
    await browser.close();
  }
  console.log(`\n${k.failures() === 0 ? "ALL PASSED" : k.failures() + " FAILED"}. Screenshots: ${SHOTS}`);
  process.exit(k.failures() ? 1 : 0);
})();
