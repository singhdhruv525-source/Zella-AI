// Emergency alert email (owner decisions, 4 Dec 2026; UX-1, UX-2, NN-11, PRV-3): the email itself, rendered as the
// worker writes it (N2), and the CRM call view saying what really happened to it, in a real browser against the local
// stand in over an ISOLATED test database. States: waiting to be queued, queued, not sent (dry run, email switched
// off), emailed, partly sent, checking, couldn't check; a call with no emergency shows nothing; the email's button opens
// the call; a call of another business isn't opened. At 1280 and 360 wide (no sideways page scroll), screenshots at
// deviceScaleFactor 2 in SHOTS. Nothing is sent: email_live stays off and the outbox is filled the way the worker does.
// Needs: sql/zella_tool_policy_shared.sql and sql/zella_emergency_alert_email.sql in the test database, the stand in
// (local-backend.mjs, ZDB=<db>) and the built app (README).   Usage: ZDB=<db> SHOTS=<folder> node tests/browser/emergency-email.cjs
const path = require("path");
const fs = require("fs");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "emergency-email");
fs.mkdirSync(SHOTS, { recursive: true });
const B = "0ef00000-0000-0000-0000-00000000000b", OTHER = "0ef00000-0000-0000-0000-00000000000c";
const OWNER = "0ef00000-0000-0000-0000-000000000001", ADMIN = "0ef00000-0000-0000-0000-000000000002", OTHER_OWNER = "0ef00000-0000-0000-0000-000000000003";
const AGENT = "0ef00000-0000-0000-0000-0000000000a1";
const EMAIL = "owner-alert@example.com";
// the email links only to an https app address (as in production); this test address leads to the local app
const APP_HTTPS = "https://app.zella-voice.test";

function fixtures() {
  k.sql(`delete from public.platform_emails where business_id in ('${B}', '${OTHER}'); delete from public.staff_notifications where business_id in ('${B}', '${OTHER}');
    delete from public.callbacks where business_id in ('${B}', '${OTHER}'); delete from public.call_messages where business_id in ('${B}', '${OTHER}');
    delete from public.calls where business_id in ('${B}', '${OTHER}');
    delete from public.ai_agent_configs where agent_id = '${AGENT}'; delete from public.business_modules where business_id in ('${B}', '${OTHER}'); delete from public.ai_agents where id = '${AGENT}';
    delete from public.business_members where business_id in ('${B}', '${OTHER}'); delete from public.businesses where id in ('${B}', '${OTHER}');
    delete from auth.users where id in ('${OWNER}', '${ADMIN}', '${OTHER_OWNER}');
    insert into auth.users (id, email, email_confirmed_at) values ('${OWNER}', '${EMAIL}', now()), ('${ADMIN}', 'admin-alert@example.com', now()), ('${OTHER_OWNER}', 'other-alert@example.com', now());
    insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
      select v.id::uuid, v.name, (select id from public.industries order by name limit 1), v.tz, true, 'active'
        from (values ('${B}', 'Alert Test Plumbing', 'America/Chicago'), ('${OTHER}', 'Other Test Plumbing', 'America/Denver')) v(id, name, tz);
    insert into public.business_members (business_id, user_id, role, status, sms_alerts) values ('${B}', '${OWNER}', 'owner', 'active', false),
      ('${B}', '${ADMIN}', 'admin', 'active', false), ('${OTHER}', '${OTHER_OWNER}', 'owner', 'active', false);
    insert into public.business_modules (business_id, module_id, enabled) select '${B}', im.id, true from public.industry_modules im
      join public.businesses b on b.industry_id = im.industry_id and b.id = '${B}' where im.is_active;
    insert into public.ai_agents (id, business_id, name, agent_type, is_default) values ('${AGENT}', '${B}', 'Ava', 'receptionist', true);
    insert into public.ai_agent_configs (agent_id, business_id, system_prompt, escalation_rules) values ('${AGENT}', '${B}', 'You answer for Alert Test Plumbing.', '{}');
    insert into public.platform_settings (key, value) values ('email_live', 'false') on conflict (key) do update set value = excluded.value;
    update public.staff_notifications set delivery_status = 'skipped' where delivery_status in ('pending', 'sending');`);
  k.sql(`select public.zella_ai_voice('zt-ui-em-1', '${B}', 'emergency', '{"phone": "+15555550141", "caller_number": "+15555550141", "summary": "Pipe burst in the basement", "name": "Jordan Test"}')`);
  k.sql(`insert into public.calls (business_id, direction, status, external_call_id, from_number) values ('${B}', 'inbound', 'answered', 'zt-ui-plain', '+15555550142'),
    ('${OTHER}', 'inbound', 'answered', 'zt-ui-other', '+15555550143')`);
  return {
    call: k.sql(`select id from public.calls where external_call_id = 'zt-ui-em-1'`),
    plain: k.sql(`select id from public.calls where external_call_id = 'zt-ui-plain'`),
    other: k.sql(`select id from public.calls where external_call_id = 'zt-ui-other'`),
  };
}

// the worker's step: claim, write N2 from the shared catalogue, queue it keyed per notification and person
async function queueLikeTheWorker() {
  const { renderEmail } = await import(path.join(__dirname, "..", "..", "web", "supabase", "functions", "_shared", "businessEmails.js"));
  const items = JSON.parse(k.sql("select public.zella_claim_notification_emails(20)")).filter((x) => x.kind === "emergency_call");
  let html = "";
  for (const it of items) {
    const list = `/app/calls?business=${it.business_id}`;
    const m = renderEmail("N2", { business: it.business_name, role: it.role, reportedAt: it.reported_at, callPath: `${list}&call=${it.call_id}`, appUrl: APP_HTTPS, mandatory: true }, { strict: true });
    const q = (s) => `$zq$${s}$zq$`;
    k.sql(`select public.zella_queue_platform_email('${it.business_id}', 'N2', 'email:N2:${it.notification_id}:${it.user_id}', ${q(it.to)}, ${q(m.subject)}, ${q(m.html)}, ${q(m.text)}, true, '${it.user_id}')`);
    k.sql(`select public.zella_finish_owner_email('${it.notification_id}', 'sent', 'queued in the platform outbox')`);
    if (it.role === "owner") html = m.html;
  }
  return { items, html };
}

// on a phone the call opens as a sheet that holds a second dialog element: read them all
const dialogText = async (p) => (await p.locator('[role="dialog"]').allInnerTexts().catch(() => [])).join("\n");
async function open(browser, id, width, tag, { route } = {}) {
  const ctx = await k.context(browser, width, 900, 2);
  if (route === "hold") await ctx.route("**/rest/v1/rpc/zella_call_alert_email*", () => new Promise(() => {}));
  if (route === "fail") await ctx.route("**/rest/v1/rpc/zella_call_alert_email*", (r) => r.fulfill({ status: 503, contentType: "application/json", body: '{"message":"unavailable"}' }));
  const p = await k.page(ctx);
  await k.signIn(p, EMAIL, "/app");
  await p.goto(`${k.APP}/app/calls?business=${B}&call=${id}`);
  return { ctx, p };
}
async function shot(p, name) { await p.screenshot({ path: path.join(SHOTS, `${name}.png`), fullPage: false }); }
const noSideways = (p) => p.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1);

async function state(browser, ids, name, want, { widths = [1280, 360], route, wait = true } = {}) {
  for (const w of widths) {
    const tag = `${name} ${w}`;
    const { ctx, p } = await open(browser, ids.call, w, tag, { route });
    await p.locator('[role="dialog"]').first().waitFor();
    if (wait) await p.locator('[role="dialog"]').getByText(want, { exact: false }).first().waitFor({ timeout: 10000 }).catch(() => {});
    else await p.waitForTimeout(1500);
    const t = await dialogText(p);
    k.check(`${tag}: the call view says "${want}"`, t.includes(want), t.slice(0, 400).replace(/\n/g, " | "));
    const section = (await p.locator('[role="dialog"] section', { has: p.getByRole("heading", { name: "Emergency email" }) }).allInnerTexts()).join(" ");
    k.check(`${tag}: no caller words or addresses in the email section`, section.includes("Emergency email") && !/@example\.com|Jordan|basement|0141/.test(section), section.slice(0, 200));
    k.check(`${tag}: no sideways page scroll`, await noSideways(p));
    await p.locator('[role="dialog"]').getByText("Emergency email", { exact: true }).first().scrollIntoViewIfNeeded().catch(() => {});
    await shot(p, `call-${name}-${w}`);
    k.check(`${tag}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await ctx.close();
  }
}

(async () => {
  k.guard();
  const browser = await k.chromium.launch();
  try {
    const ids = fixtures();
    k.check("the emergency notification names its call", k.sql(`select count(*) from public.staff_notifications where business_id = '${B}' and kind = 'emergency_call' and entity_id = '${ids.call}'`) === "1");

    await state(browser, ids, "waiting", "Waiting to be queued. Not sent yet.");
    const { items, html } = await queueLikeTheWorker();
    k.check("one email per owner and admin", items.length === 2 && k.sql(`select count(*) from public.platform_emails where business_id = '${B}' and code = 'N2'`) === "2", JSON.stringify(items.map((i) => i.to)));
    k.check("no email for the other business", k.sql(`select count(*) from public.platform_emails where business_id = '${OTHER}'`) === "0");
    k.check("no text on the email path", k.sql(`select count(*) from public.sms_messages where business_id = '${B}' and metadata ->> 'staff_alert' = 'true'`) === "0");
    await state(browser, ids, "queued", "Queued for 2 owners and admins. Not sent yet.");

    // the email itself, as written by the worker, and its button opens the call
    for (const w of [1280, 360]) {
      const ctx = await k.context(browser, w, 1100, 2);
      await ctx.route(`${APP_HTTPS}/**`, (r) => { const u = new URL(r.request().url()); return r.fulfill({ status: 302, headers: { location: k.APP + u.pathname + u.search } }); });
      const p = await k.page(ctx);
      await k.signIn(p, EMAIL, "/app");
      await p.setContent(html, { waitUntil: "load" });
      const body = (await p.locator("body").innerText()).replace(/\u00a0/g, " ");
      k.check(`email ${w}: says when, on the business's clock`, /Emergency reported on a call at [A-Z][a-z]{2} \d{1,2}, \d{4} at \d{1,2}:\d{2} (AM|PM), Chicago time\. Open the CRM to see it\./.test(body), body.slice(0, 300));
      k.check(`email ${w}: no caller name, number or words`, !/Jordan|basement|5555550141|Pipe/.test(body));
      k.check(`email ${w}: says it is always sent`, /always sent/.test(body));
      k.check(`email ${w}: has the Open the call button to the call`, (await p.getByRole("link", { name: "Open the call" }).getAttribute("href").catch(() => "")) === `${APP_HTTPS}/app/calls?business=${B}&call=${ids.call}`);
      k.check(`email ${w}: no sideways scroll`, await noSideways(p));
      await shot(p, `email-n2-${w}`);
      if (w === 1280) {
        await p.getByRole("link", { name: "Open the call" }).click();
        await p.locator('[role="dialog"]').first().waitFor({ timeout: 15000 }).catch(() => {});
        await p.locator('[role="dialog"]').getByText("Queued for 2", { exact: false }).first().waitFor({ timeout: 10000 }).catch(() => {});
        const t = await dialogText(p);
        k.check("the email's button opens that call in the CRM", t.includes("Emergency email") && t.includes("Queued for 2"), t.slice(0, 200).replace(/\n/g, " | "));
        k.check("the call id is taken out of the address", !(await p.evaluate(() => location.search)).includes("call="));
        await shot(p, "email-button-opens-call-1280");
      }
      await ctx.close();
    }

    // the dialog stays open while the emails go out: when the call's details refresh, the email state does too
    {
      const { ctx, p } = await open(browser, ids.call, 1280, "refresh");
      await p.locator('[role="dialog"]').getByText("Queued for 2", { exact: false }).first().waitFor({ timeout: 10000 }).catch(() => {});
      k.sql(`update public.platform_emails set status = 'sent', sent_at = now() where business_id = '${B}'`);
      const dlg = p.locator('[role="dialog"]').first();
      await dlg.getByLabel("What happened?").selectOption("other");
      await dlg.getByRole("button", { name: "Save outcome" }).click();
      await dlg.getByText("Emailed to 2 owners and admins.", { exact: false }).waitFor({ timeout: 10000 }).catch(() => {});
      const t = await dialogText(p);
      k.check("the open call's email state refreshes with its details (Queued becomes Emailed)", t.includes("Emailed to 2 owners and admins.") && !t.includes("Queued for 2"), t.slice(0, 300).replace(/\n/g, " | "));
      await ctx.close();
      k.sql(`update public.platform_emails set status = 'queued', sent_at = null where business_id = '${B}'; update public.calls set outcome = null where id = '${ids.call}'`);
    }
    // a handover not finished for everyone is never shown as emailed
    k.sql(`update public.staff_notifications set delivery_status = 'sending' where business_id = '${B}' and kind = 'emergency_call'`);
    await state(browser, ids, "waiting-partly", "Still handing the emails over to send.", { widths: [1280] });
    // and a failure doesn't hide it: the label stays Waiting, the failure is still said
    k.sql(`update public.platform_emails set status = 'failed' where business_id = '${B}' and user_id = '${ADMIN}'`);
    await state(browser, ids, "waiting-failed", "Couldn't be sent to 1 owner or admin yet. Still handing the emails over to send.", { widths: [1280] });
    {
      const { ctx, p } = await open(browser, ids.call, 1280, "waiting-failed label");
      await p.locator('[role="dialog"]').getByText("Still handing", { exact: false }).first().waitFor({ timeout: 10000 }).catch(() => {});
      const section = (await p.locator('[role="dialog"] section', { has: p.getByRole("heading", { name: "Emergency email" }) }).allInnerTexts()).join(" ");
      const lines = section.split("\n").map((l) => l.trim()).filter(Boolean);   // heading, then the label
      k.check("waiting with a failure: the label is Waiting", lines[0] === "Emergency email" && lines[1] === "Waiting", lines.slice(0, 3).join(" | "));
      await ctx.close();
    }
    k.sql(`update public.platform_emails set status = 'queued' where business_id = '${B}' and user_id = '${ADMIN}'`);
    k.sql(`update public.staff_notifications set delivery_status = 'sent' where business_id = '${B}' and kind = 'emergency_call'`);
    k.sql("select count(*) from public.zella_claim_platform_emails(20)");   // email_live off: recorded as a dry run
    k.check("switched off: recorded as a dry run", k.sql(`select string_agg(status, ',') from public.platform_emails where business_id = '${B}'`) === "dry_run,dry_run");
    await state(browser, ids, "dry-run", "Not sent: email is switched off, so it was recorded as a test (dry run) for 2 owners and admins.");
    k.sql(`update public.platform_emails set status = 'sent', sent_at = now() where business_id = '${B}'`);
    await state(browser, ids, "sent", "Emailed to 2 owners and admins. Last sent");
    k.sql(`update public.platform_emails set status = 'failed', sent_at = null where business_id = '${B}' and user_id = '${ADMIN}'`);
    await state(browser, ids, "partly", "Couldn't be sent to 1 owner or admin yet.");
    await state(browser, ids, "checking", "Checking the emergency email…", { widths: [1280], route: "hold" });
    await state(browser, ids, "error", "Couldn't check the emergency email.", { widths: [1280, 360], route: "fail" });

    // a call with no emergency: nothing about an emergency email
    {
      const { ctx, p } = await open(browser, ids.plain, 1280, "plain");
      await p.locator('[role="dialog"]').first().waitFor(); await p.waitForTimeout(1000);
      k.check("a call with no emergency says nothing about an emergency email", !(await dialogText(p)).includes("Emergency email"));
      await ctx.close();
    }
    // a link to a call of another business opens nothing and says so
    {
      const { ctx, p } = await open(browser, ids.other, 1280, "other");
      await p.getByText("That call isn't in this business, or you can't see it.").waitFor({ timeout: 10000 }).catch(() => {});
      k.check("a call of another business isn't opened", (await p.locator('[role="dialog"]').count()) === 0 && (await p.locator("body").innerText()).includes("That call isn't in this business"));
      await shot(p, "call-other-business-1280");
      await ctx.close();
    }
  } finally {
    await browser.close();
  }
  console.log(`\n${k.failures() === 0 ? "ALL PASSED" : k.failures() + " FAILED"}. Screenshots: ${SHOTS}`);
  process.exit(k.failures() ? 1 : 0);
})();
