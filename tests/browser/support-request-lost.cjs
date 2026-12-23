// A request to Zella Voice whose answer is lost (22 Dec 2026): the CRM looks it up by its reference before it offers
// anything, so it is never sent twice, a late arrival included; the cancellation dialog does the same and keeps the reason; a viewer is refused.
// Real browser against the local stand in over an ISOLATED test database with sql/zella_business_request_category.sql
// and sql/zella_business_request_viewer.sql applied. Desktop and phone. Nothing is sent.
// Usage: ZDB=<test db> APP_URL=... BACKEND_URL=... SHOTS=<folder> node tests/browser/support-request-lost.cjs
const path = require("path");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "support-request-lost");
const BIZ = "b3000000-0000-0000-0000-0000000000a1", OWNER = "own-a@b3.test", VIEWER = "view-a@b3.test";

(async () => {
  k.guard();
  require("fs").mkdirSync(SHOTS, { recursive: true });
  const browser = await k.chromium.launch();
  for (const [width, tag] of [[1440, "desktop"], [390, "phone"]]) {
    const ctx = await k.context(browser, width); const p = await k.page(ctx);
    // what happens to the next send, and whether the look up can be read; the rest goes to the real backend
    let send = "ok", list = "ok", lookups = 0, held = null, sends = 0, release = null;
    p.on("dialog", (d) => d.accept());   // leaving a half typed form asks first
    // to another settings page inside the app and back (no page load)
    const visit = async (to) => { await p.evaluate((x) => { history.pushState({}, "", x); dispatchEvent(new PopStateEvent("popstate")); }, to); await p.waitForTimeout(400); };
    const cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "*", "access-control-allow-methods": "*" };
    await p.route("**/rest/v1/rpc/zella_business_request*", async (route) => {
      if (route.request().method() === "POST") sends++;
      if (route.request().method() !== "POST" || send === "ok") return route.fallback();
      if (send === "refused") { send = "ok"; return route.fulfill({ status: 400, headers: cors, contentType: "application/json", body: JSON.stringify({ code: "23514", message: 'new row for relation "support_tickets" violates check constraint "x"' }) }); }
      if (send === "stored") await fetch(k.BACKEND + "/rest/v1/rpc/zella_business_request", { method: "POST", headers: route.request().headers(), body: route.request().postData() });
      if (send === "slow") { send = "ok"; await new Promise((r) => { release = r; }); return route.fallback(); }
      if (send === "late") held = { method: "POST", headers: route.request().headers(), body: route.request().postData() };
      send = "ok"; return route.abort();
    });
    await p.route("**/rest/v1/support_tickets?*", (route) => { if (/ref=eq|%3E%3Eref=eq/.test(route.request().url())) { lookups++; if (list === "down") return route.abort(); } return route.fallback(); });
    await k.signIn(p, OWNER);
    const count = (subject) => Number(k.sql(`select count(*) from public.support_tickets where business_id = '${BIZ}' and subject = '${subject}'`));
    const id = `${tag} ${Date.now().toString(36)}`;
    const subj = p.locator(".zs-field:has-text('Subject') input").first(), details = p.locator(".zs-field:has-text('Details') textarea").first();
    // locked words can't be changed, but keyboard and screen reader users still reach and read them
    const locked = async (el) => !(await el.isEditable()) && !(await el.isDisabled()) && await el.evaluate((x) => { x.focus(); return document.activeElement === x; });
    const main = p.locator(".zs-savebar button.primary").first(), bar = p.locator(".zs-savebar-state").first();
    await p.goto(k.APP + "/app/settings/help/tickets"); await subj.waitFor();
    const fill = async (s) => { await subj.fill(s); await details.fill("Words I typed"); };

    await fill(`Arrived ${id}`); send = "stored"; await main.click();
    await p.waitForSelector("text=The connection dropped, but your request arrived. Zella Voice support replies here, under Your requests.");
    k.check(`${tag}: it arrived: said so, the form is empty, one ticket`, (await subj.inputValue()) === "" && (await details.inputValue()) === "" && count(`Arrived ${id}`) === 1 && (await main.innerText()) === "Send");
    await p.locator("tr", { hasText: `Arrived ${id}` }).waitFor(); k.check(`${tag}: and it is in Your requests`, true);

    await fill(`Lost ${id}`); send = "gone"; await main.click();
    await p.waitForSelector("text=The connection dropped and your request didn't arrive. What you typed is still here. Try again.");
    k.check(`${tag}: it didn't arrive: Try again, the text kept, no ticket`, (await main.innerText()) === "Try again" && (await details.inputValue()) === "Words I typed" && count(`Lost ${id}`) === 0);
    await main.click(); await p.waitForSelector("text=Sent. Zella Voice support replies here, under Your requests.");
    k.check(`${tag}: Try again sends it once`, count(`Lost ${id}`) === 1);

    // the first one arrives only after both looks: Try again carries its reference, so it is answered, not stored twice
    await fill(`Late ${id}`); send = "late"; await main.click();
    await p.waitForSelector("text=The connection dropped and your request didn't arrive."); const none = count(`Late ${id}`);
    await fetch(k.BACKEND + "/rest/v1/rpc/zella_business_request", held);
    await main.click(); await p.waitForSelector("text=Sent. Zella Voice support replies here, under Your requests.");
    k.check(`${tag}: a late arrival and Try again are one request`, none === 0 && count(`Late ${id}`) === 1);

    await fill(`Unsure ${id}`); send = "stored"; list = "down"; await main.click();
    await p.waitForSelector("text=/so we can't tell if your request was sent/");
    k.check(`${tag}: the list can't be read: Check again, not Try again, the text shown but locked`, (await main.innerText()) === "Check again" && (await subj.inputValue()) === `Unsure ${id}` && await locked(subj));
    await p.screenshot({ path: path.join(SHOTS, `form-unsure-${tag}.png`) });
    await main.click(); await p.waitForTimeout(3500);
    k.check(`${tag}: still unknown: nothing more is sent`, (await bar.innerText()).includes("can't tell") && count(`Unsure ${id}`) === 1);
    // no way out of it but Check again: nothing typed can be thrown away, and another page and back shows it as it was
    k.check(`${tag}: Cancel waits while it isn't known`, await p.locator(".zs-savebar button", { hasText: "Cancel" }).first().isDisabled());
    const sent = sends;
    await visit("/app/settings/help/status"); const left = !(await subj.isVisible());
    await visit("/app/settings/help/tickets"); await subj.waitFor();
    k.check(`${tag}: another page and back: the same request, still locked, Check again`, left && (await subj.inputValue()) === `Unsure ${id}` && (await details.inputValue()) === "Words I typed" && await locked(subj) && await locked(details) && (await main.innerText()) === "Check again" && (await bar.innerText()).includes("can't tell"), await bar.innerText());
    list = "ok"; await main.click(); await p.waitForSelector("text=The connection dropped, but your request arrived.");
    k.check(`${tag}: and Check again sent nothing`, sends === sent, String(sends - sent));
    k.check(`${tag}: once the list loads it is found, never sent twice`, count(`Unsure ${id}`) === 1 && (await subj.inputValue()) === "" && await subj.isEditable());

    await fill(`Refused ${id}`); send = "refused"; const before = lookups; await main.click();
    await p.waitForSelector("text=Your request wasn't sent. What you typed is still here. Try again.");
    k.check(`${tag}: a definite failure offers Try again at once`, (await main.innerText()) === "Try again" && lookups === before);

    // Feedback keeps its own (CodeAnt on #959): locked there after leaving, while Support requests stays open for another
    await p.goto(k.APP + "/app/settings/help/feedback"); await subj.waitFor();
    const type = p.locator(".zs-field:has-text('Type') select").first(); await type.selectOption("issue");
    await fill(`Feedback ${id}`); send = "stored"; list = "down"; await main.click(); await p.waitForSelector("text=/so we can't tell if your request was sent/");
    await visit("/app/settings/help/tickets"); await subj.waitFor();
    k.check(`${tag}: feedback that isn't known doesn't lock Support requests`, (await subj.inputValue()) === "" && await subj.isEditable());
    await visit("/app/settings/help/feedback"); await subj.waitFor();
    k.check(`${tag}: and is locked on Feedback after coming back, whatever Type was chosen`, (await subj.inputValue()) === `Feedback ${id}` && (await type.inputValue()) === "issue" && await type.isDisabled() && await locked(subj) && (await main.innerText()) === "Check again");
    list = "ok"; await main.click(); await p.waitForSelector("text=The connection dropped, but your request arrived.");
    k.check(`${tag}: feedback is stored once`, count(`Feedback ${id}`) === 1);

    // the send is still on its way when the person comes back and checks: it is never said not to have arrived, and once
    // its answer is in, the same Check again settles it. Nothing is sent twice
    await p.goto(k.APP + "/app/settings/help/tickets"); await subj.waitFor();
    await fill(`Slow ${id}`); send = "slow"; await main.click(); await p.waitForTimeout(300); const slow = sends;
    await visit("/app/settings/help/status"); await visit("/app/settings/help/tickets"); await subj.waitFor();
    await main.click(); await p.waitForTimeout(3500);
    k.check(`${tag}: a check while the send is on its way stays Check again, locked`, (await main.innerText()) === "Check again" && await locked(subj) && (await bar.innerText()).includes("may already have been sent"), await bar.innerText());
    list = "down"; await main.click(); await p.waitForTimeout(300); release(); await p.waitForSelector("text=The connection dropped, but your request arrived.");
    k.check(`${tag}: the send's own answer settles a later check that can't read the list`, sends === slow && count(`Slow ${id}`) === 1 && await subj.isEditable());
    list = "ok"; await visit("/app/settings/help/status"); await visit("/app/settings/help/tickets"); await subj.waitFor();
    k.check(`${tag}: and nothing is locked afterwards`, (await subj.inputValue()) === "" && await subj.isEditable());

    // the cancellation dialog
    const cancels = () => Number(k.sql(`select count(*) from public.support_tickets where business_id = '${BIZ}' and metadata ->> 'kind' = 'cancellation' and description = 'Moving away ${id}'`));
    await p.goto(k.APP + "/app/settings/billing/cancellation"); await p.click('button:has-text("Request cancellation")');
    const dialog = p.getByRole("dialog"), reason = dialog.locator("textarea"), go = dialog.locator(".zs-dialog-foot button").last();
    await reason.fill(`Moving away ${id}`); send = "stored"; list = "down"; await go.click();
    await dialog.locator("text=/so we can't tell if your request was sent. Your reason is still here. Check again/").waitFor();
    k.check(`${tag}: cancellation: the dialog stays, the reason kept, Check again`, (await go.innerText()) === "Check again" && (await reason.inputValue()) === `Moving away ${id}`);
    await p.screenshot({ path: path.join(SHOTS, `cancel-unsure-${tag}.png`) });
    const same = async () => (await go.innerText()) === "Check again" && (await reason.inputValue()) === `Moving away ${id}` && await locked(reason) && await go.isEnabled();
    k.check(`${tag}: cancellation: the reason can't be changed while it isn't known`, await same());
    await dialog.getByRole("button", { name: "Cancel" }).click(); await p.click('button:has-text("Request cancellation")'); await dialog.waitFor();
    k.check(`${tag}: cancellation: closed and opened again, the same reason, locked`, await same());
    await dialog.getByRole("button", { name: "Cancel" }).click();
    await visit("/app/settings/help/status"); await visit("/app/settings/billing/cancellation"); await p.click('button:has-text("Request cancellation")'); await dialog.waitFor();
    k.check(`${tag}: cancellation: another page and back, the same`, await same());
    list = "ok"; await go.click(); await p.waitForSelector("text=The connection dropped, but your request arrived. The Zella Voice team confirms the end date with you");
    k.check(`${tag}: cancellation: found, sent once, the dialog closed`, cancels() === 1 && !(await dialog.isVisible()));
    await p.click('button:has-text("Request cancellation")'); await reason.fill(`Moving away ${id}`); send = "gone"; await go.click();
    await dialog.locator("text=The connection dropped and your request didn't arrive. Your reason is still here. Try again.").waitFor();
    k.check(`${tag}: cancellation that didn't arrive: Try again, the reason kept`, (await go.innerText()) === "Try again" && (await reason.inputValue()) === `Moving away ${id}` && cancels() === 1);
    await dialog.getByRole("button", { name: "Cancel" }).click(); await p.click('button:has-text("Request cancellation")'); await dialog.waitFor();
    k.check(`${tag}: cancellation: closed and opened again, it still says why, with the reason and Try again`, (await go.innerText()) === "Try again" && (await reason.inputValue()) === `Moving away ${id}` && await reason.isEditable() && /your request didn't arrive/.test(await dialog.innerText()), await dialog.innerText());
    await reason.fill(`Moving away soon ${id}`); await dialog.getByRole("button", { name: "Cancel" }).click(); await p.click('button:has-text("Request cancellation")'); await dialog.waitFor();
    k.check(`${tag}: cancellation: a reason edited after the failure is kept too`, (await reason.inputValue()) === `Moving away soon ${id}` && await reason.isEditable(), await reason.inputValue());
    k.check(`${tag}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await ctx.close();
  }
  const ctx = await k.context(browser, 1440); const p = await k.page(ctx); await k.signIn(p, VIEWER); await p.goto(k.APP + "/app/settings/help/tickets");
  await p.waitForSelector("text=Viewers can't send requests."); k.check("a viewer sees no form", !(await p.isVisible('button:has-text("Send")'))); await ctx.close();
  const r = await fetch(k.BACKEND + "/rest/v1/rpc/zella_business_request", { method: "POST", headers: { authorization: `Bearer ${await k.token(VIEWER)}`, apikey: "sb_publishable_local_test_only", "content-type": "application/json" }, body: JSON.stringify({ p_business_id: BIZ, p_kind: "support", p_subject: "Viewer direct", p_description: "" }) });
  k.check("a viewer calling the function directly is refused", r.status >= 400 && /NOT_ALLOWED/.test(await r.text()), String(r.status));
  await browser.close();
  console.log(k.failures() ? `${k.failures()} FAILED` : "ALL PASSED");
  process.exit(k.failures() ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
