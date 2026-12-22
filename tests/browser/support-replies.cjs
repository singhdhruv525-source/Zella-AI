// OPS-25 (and OPS-27 filters): a business opens a support request, Zella Voice support replies from Support tickets,
// the business reads the reply in Settings and answers; staff can read but not answer; internal notes never reach the
// business. Real browser against the local stand in over an ISOLATED test database with sql/zella_support_notes.sql
// and sql/zella_support_replies.sql applied. Desktop (1440x900) and phone (390 wide). Nothing is sent.
// Usage: ZDB=<test db> APP_URL=... BACKEND_URL=... SHOTS=<folder> node tests/browser/support-replies.cjs
const path = require("path");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "support-replies");
const ADMIN = "admin@zella.test", OWNER = "own-a@b3.test", STAFF = "staff-a@b3.test";
const BIZ = "b3000000-0000-0000-0000-0000000000a1";

(async () => {
  k.guard();
  require("fs").mkdirSync(SHOTS, { recursive: true });
  k.check("the test database has support replies", k.sql("select to_regclass('public.support_ticket_messages') is not null") === "t");
  const browser = await k.chromium.launch();
  for (const [width, tag] of [[1440, "desktop"], [390, "phone"]]) {
    const subject = `Calls drop after 10 seconds ${tag} ${Date.now().toString(36)}`;
    // 1. the business opens an urgent request from Settings
    let ctx = await k.context(browser, width); let p = await k.page(ctx);
    await k.signIn(p, OWNER);
    await p.goto(k.APP + "/app/settings/help/tickets");
    await p.locator("label:has-text('Type') select, .zs-field:has-text('Type') select").first().selectOption("issue");
    await p.locator(".zs-field:has-text('Subject') input, label:has-text('Subject') input").first().fill(subject);
    await p.locator("text=Urgent: calls or bookings").click();
    await p.click('button:has-text("Send")');
    await p.waitForSelector(`text=${subject}`);
    const ticket = k.sql(`select id from public.support_tickets where subject = '${subject}'`);
    k.check(`${tag}: the request is a ticket`, /^[0-9a-f-]{36}$/.test(ticket));
    k.check(`${tag}: an urgent request raises a platform alert`, k.sql(`select count(*) from public.platform_alerts where kind = 'support_urgent_ticket' and dedupe_key = '${ticket}'`) === "1");
    const ownerErrors = p.errors.slice(); await ctx.close();

    // 2. Zella Voice support replies, and adds an internal note
    ctx = await k.context(browser, width); p = await k.page(ctx);
    await k.signIn(p, ADMIN);
    await p.goto(k.APP + "/support");
    // a ticket that has waited three days without a reply is overdue; the request just opened isn't yet
    const show = (name) => p.getByRole("group", { name: "Show" }).getByRole("button", { name, exact: true }).click();
    const overdue = `Overdue fixture ${tag} ${Date.now().toString(36)}`;
    const filler = `Filler ${tag} ${Date.now().toString(36)}`;
    // the ids are chosen here, before the inserts, so the clean up knows them whatever an insert or a wait does
    const { randomUUID } = require("crypto");
    const overdueId = randomUUID(), fillerIds = Array.from({ length: 500 }, () => randomUUID());
    try {
      k.sql(`insert into public.support_tickets (id, business_id, subject, status, priority, category, created_at) values ('${overdueId}', '${BIZ}', '${overdue}', 'open', 'normal', 'other', now() - interval '3 days')`);
      // 500 newer resolved tickets put it outside the regular list (the newest 500), so only the server's overdue read
      // can find it
      k.sql(`insert into public.support_tickets (id, business_id, subject, status, priority, category, created_at, resolved_at) select f.id, '${BIZ}', '${filler} ' || f.n, 'resolved', 'normal', 'other', now() - interval '1 hour', now() from unnest('{${fillerIds.join(",")}}'::uuid[]) with ordinality f(id, n)`);
      await p.reload(); await p.waitForSelector(`text=${subject}`);
      await show("All");
      await p.waitForSelector(`text=${filler} 1`);
      k.check(`${tag}: the overdue ticket is not in the regular list`, !(await p.isVisible(`text=${overdue}`)));
      await show("Waiting too long");
      await p.waitForSelector(`text=${overdue}`);
      k.check(`${tag}: Waiting too long shows the overdue ticket from the server and not the new one`, await p.isVisible(`text=${overdue}`) && !(await p.isVisible(`text=${subject}`)));
    } finally {
      // only the rows this run inserted, by id
      k.sql(`delete from public.support_tickets where business_id = '${BIZ}' and id = any ('{${[overdueId, ...fillerIds].join(",")}}'::uuid[])`);
    }
    await show("Open and in progress");
    // the row says what was asked, on a phone too
    const row = width < 700 ? p.locator("button.pn-item", { hasText: subject }) : p.locator("tr", { hasText: subject });
    k.check(`${tag}: the ticket's row says what was asked`, (await row.innerText()).includes("Something isn't working"));
    if (width < 700) k.check(`${tag}: its summary shows whole: what was asked, the assignee and the time`,
      await row.locator("small").evaluate((el) => el.scrollWidth <= el.clientWidth && el.scrollHeight <= el.clientHeight + 1 && /Not assigned\. .*(ago|now)/i.test(el.textContent)));
    await p.waitForTimeout(400); await p.screenshot({ path: path.join(SHOTS, `admin-list-${tag}.png`) });
    if (width < 700) await row.click(); else await p.getByRole("button", { name: `Open ${subject}` }).click();
    // the ticket just opened says it has no reply yet
    await p.locator("[data-view-heading]", { hasText: subject }).waitFor();
    await p.locator("text=No replies yet.").waitFor();
    k.check(`${tag}: the ticket says what was asked`, await p.isVisible("text=/Something isn't working\\. Opened/"));
    await p.getByLabel("Reply to the business").fill("We are looking at your phone line now.");
    await p.click('button:has-text("Send reply")');
    // it waits 10 seconds with Undo, then it is sent
    await p.waitForSelector("text=We are looking at your phone line now.");
    k.check(`${tag}: nothing is sent while Undo is offered`, k.sql(`select count(*) from public.support_ticket_messages where ticket_id = '${ticket}'`) === "0");
    await p.fill('textarea[placeholder="Add a note for the Zella Voice team"]', "Internal: carrier issue suspected");
    await p.click('button:has-text("Add note")');
    await p.waitForSelector("text=Internal: carrier issue suspected");
    await p.waitForSelector("text=First reply:", { timeout: 30000 });   // once the 10 seconds of Undo have passed
    k.check(`${tag}: the reply sets the first response time`, k.sql(`select first_response_at is not null from public.support_tickets where id = '${ticket}'`) === "t");
    k.check(`${tag}: the ticket_update audit entry records the reply`, k.sql(`select count(*) from public.audit_logs where action = 'ticket.updated' and new_data ->> 'reply_added' = 'true' and entity_id = '${ticket}'`) !== "0");
    k.check(`${tag}: the owner is told in the app only`, k.sql(`select delivery_status || ':' || sms_status from public.staff_notifications where kind = 'support_reply' and entity_id = '${ticket}'`) === "skipped:skipped");
    await p.waitForTimeout(800); await p.screenshot({ path: path.join(SHOTS, `admin-reply-${tag}.png`), fullPage: true });
    const adminErrors = p.errors.slice(); await ctx.close();

    // 3. the owner reads the reply and answers
    ctx = await k.context(browser, width); p = await k.page(ctx);
    await k.signIn(p, OWNER);
    await p.goto(k.APP + "/app/settings/help/tickets");
    await p.locator("tr", { hasText: subject }).locator('button:has-text("Conversation")').click();
    await p.waitForSelector("text=We are looking at your phone line now.");
    k.check(`${tag}: the owner reads Zella Voice's reply`, true);
    k.check(`${tag}: and never the internal note`, !(await p.isVisible("text=carrier issue suspected")));
    await p.fill('textarea[maxlength="4000"]', "Thanks, it happens on every call.");
    await p.click('button:has-text("Send answer")');
    await p.waitForSelector("text=Thanks, it happens on every call.");
    await p.waitForTimeout(800); await p.screenshot({ path: path.join(SHOTS, `business-thread-${tag}.png`), fullPage: true });
    const owner2Errors = p.errors.slice(); await ctx.close();

    // 4. staff read but can't answer; the database refuses them too
    ctx = await k.context(browser, width); p = await k.page(ctx);
    await k.signIn(p, STAFF);
    await p.goto(k.APP + "/app/settings/help/tickets");
    await p.locator("tr", { hasText: subject }).locator('button:has-text("Conversation")').click();
    await p.waitForSelector("text=Thanks, it happens on every call.");
    k.check(`${tag}: staff read the conversation, with no answer box`, await p.isVisible("text=Owners, admins and managers can answer.") && !(await p.isVisible('button:has-text("Send answer")')));
    const staffErrors = p.errors.slice(); await ctx.close();
    const tok = await k.token(STAFF);
    const r = await fetch(k.BACKEND + "/rest/v1/rpc/zella_business_ticket_reply", { method: "POST", headers: { authorization: `Bearer ${tok}`, apikey: "sb_publishable_local_test_only", "content-type": "application/json" }, body: JSON.stringify({ p_ticket: ticket, p_body: "sneaky" }) });
    k.check(`${tag}: a staff member calling the database directly is refused`, r.status >= 400 && /NOT_ALLOWED/.test(await r.text()), String(r.status));
    k.check(`${tag}: no page errors`, [...ownerErrors, ...adminErrors, ...owner2Errors, ...staffErrors].length === 0, [...ownerErrors, ...adminErrors, ...owner2Errors, ...staffErrors].join(" | "));
  }
  await browser.close();
  console.log(k.failures() ? `${k.failures()} FAILED` : "ALL PASSED");
  process.exit(k.failures() ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
