// Sidebar logo and the one look, in a real browser against the local stand-in (see README.md). Test data only.
// Checks, for the admin dashboard and the CRM:
//  - the Zella Voice look (the one look, D-283) shows with or without a saved look; an old saved Classic or Glass
//    look opens in the Zella Voice look with the colour logo;
//  - expanded: the full official logo, not stretched, inside the sidebar, the bar symbol exactly on the logo's bars;
//  - collapsed (dock, tablet rail): only the bars, centred, same size;
//  - the transition: frames during expand and collapse never stretch the bars, never cut the visible wordmark off,
//    and never scroll the page sideways; reduced motion turns the movement off;
//  - the phone drawer shows the expanded logo; "Zella Voice" is the accessible name in every state.
// Usage: node tests/browser/brand-check.cjs   (env OUT for screenshots)
const { chromium } = require("playwright");
const { execFileSync } = require("child_process");
const path = require("path");
const APP = process.env.APP_URL ?? "http://localhost:5199", BACKEND = process.env.BACKEND_URL ?? "http://localhost:54321";
const OUT = process.env.OUT ?? "/tmp";
const PG = ["-h", process.env.ZPG_HOST ?? "/var/lib/postgresql/zella-sec", "-p", process.env.ZPG_PORT ?? "55433", "-U", "postgres", "-d", process.env.ZDB ?? "zella_ui", "-AtqX", "-c"];
const { PSQL_ENV, requireIsolated } = require("./isolated-db.cjs");
requireIsolated(PG[1], PG[3], PG[7]);
const sql = (q) => execFileSync("psql", [...PG, q], { env: PSQL_ENV }).toString().trim();
const B1 = "b0000000-0000-0000-0000-000000000001";
let fails = 0;
const check = (name, ok, detail = "") => { if (!ok) fails++; console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ` - ${detail}` : ""}`); };
const look = (email, value) => sql(`update auth.users set raw_user_meta_data = ${value ? `coalesce(raw_user_meta_data,'{}') || '{"zella_appearance": ${JSON.stringify(value)}}'::jsonb` : "raw_user_meta_data - 'zella_appearance'"} where email = '${email}'`);

async function open(browser, email, route, { width = 1280, height = 860, reduced = false } = {}) {
  const ctx = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 2, reducedMotion: reduced ? "reduce" : "no-preference" });
  await ctx.addInitScript((id) => localStorage.setItem("zella.lastBusiness", id), B1);
  await ctx.route("https://zlocal.supabase.co/**", async (r) => {
    const q = r.request();
    const res = await fetch(q.url().replace("https://zlocal.supabase.co", BACKEND), { method: q.method(), headers: q.headers(), body: ["GET", "HEAD"].includes(q.method()) ? undefined : q.postDataBuffer() });
    await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
  });
  const p = await ctx.newPage();
  await p.goto(APP + (email.includes("zella.test") ? "/" : "/app"));
  await p.fill('input[type="email"]', email);
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1");
  await p.click('button[type="submit"]');
  await p.waitForTimeout(2500);
  if (route) { await p.goto(APP + route); await p.waitForTimeout(2000); }
  return { ctx, p };
}

// Where everything is, right now.
const measure = (p, side) => p.evaluate((side) => {
  const s = document.querySelector(side), b = s?.querySelector(".zv-brand");
  if (!b) return null;
  const vis = [...b.querySelectorAll(".zv-brand-full")].find((e) => getComputedStyle(e).display !== "none");
  const mark = b.querySelector(".zv-brand-mark"), logo = b.querySelector(".zv-brand-logo");
  const r = (e) => { const x = e.getBoundingClientRect(); return { x: x.x, y: x.y, w: x.width, h: x.height, r: x.right }; };
  const sr = r(s), cs = getComputedStyle(s);
  return {
    theme: document.documentElement.dataset.zellaTheme, sidebar: document.documentElement.dataset.zellaSidebar,
    side: sr, innerL: sr.x + parseFloat(cs.paddingLeft) + parseFloat(cs.borderLeftWidth), innerR: sr.r - parseFloat(cs.paddingRight),
    full: r(vis), fullOpacity: Number(getComputedStyle(vis).opacity), fullSrc: vis.getAttribute("src"),
    natural: vis.naturalWidth / vis.naturalHeight, mark: r(mark), markNatural: mark.naturalWidth / mark.naturalHeight,
    label: logo.getAttribute("aria-label"), role: logo.getAttribute("role"),
    scrollX: document.documentElement.scrollWidth - document.documentElement.clientWidth,
    duration: getComputedStyle(mark).transitionDuration,
    dock: (() => { const d = b.querySelector(".zv-dock"); if (!d || getComputedStyle(d).display === "none") return null;
      const x = d.getBoundingClientRect(); return { x: x.x, y: x.y, w: x.width, h: x.height, text: d.innerText.replace(/chevron_left/g, "").trim(), label: d.getAttribute("aria-label") }; })(),
    scrollbars: [s, s.querySelector(".owner-nav"), s.querySelector('[data-sidebar="content"]')].filter(Boolean).map((e) => e.offsetWidth - e.clientWidth - parseFloat(getComputedStyle(e).borderLeftWidth) - parseFloat(getComputedStyle(e).borderRightWidth)),
    scrolls: s.scrollHeight > s.clientHeight || Boolean(s.querySelector('[data-sidebar="content"]')?.scrollHeight > s.querySelector('[data-sidebar="content"]')?.clientHeight) || Boolean(s.querySelector(".owner-nav") && s.querySelector(".owner-nav").scrollHeight > s.querySelector(".owner-nav").clientHeight),
  };
}, side);

function expandedOk(m, tag) {
  check(`${tag}: full logo shown`, m.fullOpacity > 0.99, `opacity ${m.fullOpacity}`);
  check(`${tag}: logo keeps its proportions`, Math.abs(m.full.w / m.full.h - m.natural) < 0.02, `${(m.full.w / m.full.h).toFixed(3)} vs ${m.natural.toFixed(3)}`);
  check(`${tag}: logo fits inside the sidebar`, m.full.x >= m.innerL - 0.5 && m.full.r <= m.innerR + 0.5, `${m.full.x.toFixed(1)}-${m.full.r.toFixed(1)} in ${m.innerL.toFixed(1)}-${m.innerR.toFixed(1)}`);
  const ex = m.full.x + m.full.w * 0.282524, ey = m.full.y + m.full.h * 0.001587;
  check(`${tag}: bar symbol sits on the logo's own bars`, Math.abs(m.mark.x - ex) < 0.6 && Math.abs(m.mark.y - ey) < 0.6 && Math.abs(m.mark.h - m.full.h * 0.980952) < 0.6, `dx ${(m.mark.x - ex).toFixed(2)}, dy ${(m.mark.y - ey).toFixed(2)}`);
}
function collapsedOk(m, tag, markH) {
  check(`${tag}: wordmark hidden`, m.fullOpacity < 0.01, `opacity ${m.fullOpacity}`);
  const c = (m.innerL + m.innerR) / 2, mc = m.mark.x + m.mark.w / 2;
  check(`${tag}: bars centred`, Math.abs(c - mc) < 1, `off by ${(mc - c).toFixed(2)}px`);
  check(`${tag}: bars same size as expanded, not stretched`, Math.abs(m.mark.h - markH) < 0.3 && Math.abs(m.mark.w / m.mark.h - m.markNatural) < 0.02, `${m.mark.w.toFixed(2)}x${m.mark.h.toFixed(2)}`);
  check(`${tag}: accessible name stays`, m.role === "img" && m.label === "Zella Voice");
}

(async () => {
  const browser = await chromium.launch();
  // The CRM's sidebar is the kit's (22 Dec 2026): the header's menu button folds it, so there is no arrow beside the logo,
  // and under 1024 wide it is a sheet that opens in full, so there is no icon rail.
  const apps = [
    { name: "admin", email: "admin@zella.test", side: ".owner-sidebar", route: "/", tablet: 850, toggle: ".owner-sidebar .zv-dock", menu: ".owner-menu-btn" },
    { name: "crm", email: "owner@glow.test", side: '[data-sidebar="sidebar"]', route: "/app", tablet: 1000, sheet: true, toggle: '[data-sidebar="trigger"]:visible', menu: '[data-sidebar="trigger"]:visible' },
  ];
  for (const a of apps) {
    // default theme (no saved look) and sidebar states
    look(a.email, null);
    const { ctx, p } = await open(browser, a.email, a.route);
    let m = await measure(p, a.side);
    check(`${a.name}: no saved look -> the Zella Voice look, no look attribute`, m.theme === undefined, m.theme);
    check(`${a.name}: colour logo on the light sidebar`, m.fullSrc.endsWith("zella-voice-logo-sidebar.png"));
    expandedOk(m, `${a.name} expanded`);
    const markH = m.mark.h;
    if (a.sheet) {
      const t = await p.locator(a.toggle).first().boundingBox();
      check(`${a.name}: one menu button in the header, 44px, with a name, and no arrow beside the logo`, m.dock === null && t && t.width >= 44 && t.height >= 44 && await p.getByRole("button", { name: "Show or hide the menu" }).count() >= 1, JSON.stringify(t));
    } else {
    check(`${a.name}: shrink arrow at the top, level with the logo, in the default theme`, m.dock && Math.abs((m.dock.y + m.dock.h / 2) - (m.full.y + m.full.h / 2)) < 1 && m.dock.x > m.full.r, JSON.stringify(m.dock));
    check(`${a.name}: the arrow is just an arrow (no text), with a name`, m.dock && m.dock.text === "" && m.dock.label === "Shrink the sidebar to icons", JSON.stringify(m.dock));
    }
    check(`${a.name}: no scrollbar shown on the sidebar`, m.scrollbars.every((w) => w <= 0.5), JSON.stringify(m.scrollbars));
    await p.screenshot({ path: path.join(OUT, `brand-${a.name}-expanded.png`), clip: { x: 0, y: 0, width: 420, height: 320 } });

    // collapse, sampling frames during the transition
    await p.click(a.toggle);
    const frames = [];
    for (let i = 0; i < 8; i++) { frames.push(await measure(p, a.side)); await p.waitForTimeout(35); }
    await p.waitForTimeout(400);
    m = await measure(p, a.side);
    collapsedOk(m, `${a.name} collapsed`, markH);
    if (!a.sheet) check(`${a.name} collapsed: arrow centred under the bars, named Expand`, m.dock && Math.abs((m.dock.x + m.dock.w / 2) - (m.mark.x + m.mark.w / 2)) < 1.5 && m.dock.y > m.mark.y + m.mark.h && m.dock.label === "Expand the sidebar", JSON.stringify(m.dock));
    check(`${a.name} collapsed: no scrollbar`, m.scrollbars.every((w) => w <= 0.5) , JSON.stringify(m.scrollbars));
    await p.locator(a.side).evaluate((e) => e.scrollTo(0, 0));
    await p.screenshot({ path: path.join(OUT, `brand-${a.name}-collapsed.png`), clip: { x: 0, y: 0, width: 420, height: 320 } });
    const bad = frames.filter((f) => Math.abs(f.mark.h - markH) > 0.3 || (f.fullOpacity > 0.05 && f.full.r > f.side.r + 0.5) || f.scrollX > 0);
    check(`${a.name} collapsing: bars keep their size, visible wordmark never cut off, no sideways scroll`, bad.length === 0, `${bad.length} bad of ${frames.length} frames`);
    check(`${a.name}: the movement is animated (240 ms)`, frames[0].duration.includes("0.24s"), frames[0].duration);

    // a frame in the middle of expanding, for people to look at
    await p.click(a.toggle); await p.waitForTimeout(120);
    await p.screenshot({ path: path.join(OUT, `brand-${a.name}-mid-expand.png`), clip: { x: 0, y: 0, width: 420, height: 320 } });
    await p.waitForTimeout(500); await p.click(a.toggle); await p.waitForTimeout(500);
    // expand again, sampling frames
    await p.click(a.toggle);
    const back = [];
    for (let i = 0; i < 8; i++) { back.push(await measure(p, a.side)); await p.waitForTimeout(35); }
    await p.waitForTimeout(400);
    const bad2 = back.filter((f) => Math.abs(f.mark.h - markH) > 0.3 || (f.fullOpacity > 0.05 && f.full.r > f.side.r + 0.5) || f.scrollX > 0);
    check(`${a.name} expanding: bars keep their size, visible wordmark never cut off, no sideways scroll`, bad2.length === 0, `${bad2.length} bad of ${back.length} frames`);
    expandedOk(await measure(p, a.side), `${a.name} expanded again`);
    await ctx.close();

    // tablet: the CRM opens its menu as a sheet, in full
    if (a.sheet) {
      const { ctx, p } = await open(browser, a.email, a.route, { width: a.tablet });
      check(`${a.name} tablet (${a.tablet}px): no menu beside the page until it is opened`, await p.locator(`${a.side}:visible`).count() === 0);
      await p.locator(a.menu).first().click(); await p.waitForTimeout(500);
      expandedOk(await measure(p, a.side), `${a.name} tablet menu`);
      await ctx.close();
    } else {
      // tablet rail: collapsed without the dock
      const { ctx, p } = await open(browser, a.email, a.route, { width: a.tablet });
      const t = await measure(p, a.side);
      collapsedOk(t, `${a.name} tablet rail (${a.tablet}px)`, markH);
      check(`${a.name} tablet rail: no arrow (the sidebar is narrow anyway)`, t.dock === null);
      await ctx.close();
    }
    // phone drawer: expanded
    {
      const { ctx, p } = await open(browser, a.email, a.route, { width: 390, height: 844 });
      await p.locator(a.menu).first().click();
      await p.waitForTimeout(500);
      const d = await measure(p, a.side);
      expandedOk(d, `${a.name} phone drawer`);
      await p.locator(a.side).screenshot({ path: path.join(OUT, `brand-${a.name}-phone.png`) });
      await ctx.close();
    }
    // a short window: the menu scrolls without a scrollbar, and the logo stays where it is
    for (const [w, h, phone] of [[1280, 520, false], [390, 600, true]]) {
      const { ctx, p } = await open(browser, a.email, a.route, { width: w, height: h });
      if (phone) { await p.locator(a.menu).first().click(); await p.waitForTimeout(500); }
      const before = await measure(p, a.side);
      const moved = await p.evaluate((side) => {
        const s = document.querySelector(side);
        const box = [s.querySelector('[data-sidebar="content"]'), s.querySelector(".owner-nav"), s].find((e) => e && e.scrollHeight > e.clientHeight + 1);
        if (!box) return { scrolled: 0 };
        box.scrollTop = box.scrollHeight;
        const sb = box.offsetWidth - box.clientWidth;
        return { scrolled: box.scrollTop, sb };
      }, a.side);
      await p.waitForTimeout(200);
      const after = await measure(p, a.side);
      const tag = `${a.name} ${phone ? "phone menu" : "short window"}`;
      check(`${tag}: the menu scrolls, with no scrollbar`, moved.scrolled > 0 && moved.sb <= 0.5, JSON.stringify(moved));
      check(`${tag}: the logo stays put while the menu scrolls`, Math.abs(after.mark.y - before.mark.y) < 0.5 && after.mark.y >= after.side.y, `logo y ${before.mark.y.toFixed(1)} -> ${after.mark.y.toFixed(1)}`);
      if (!phone) await p.screenshot({ path: path.join(OUT, `brand-${a.name}-scrolled.png`), clip: { x: 0, y: 0, width: 300, height: h } });
      await ctx.close();
    }
    // reduced motion: no movement
    {
      const { ctx, p } = await open(browser, a.email, a.route, { reduced: true });
      const r = await measure(p, a.side);
      check(`${a.name}: reduced motion turns the movement off`, parseFloat(r.duration) < 0.001, r.duration);
      await ctx.close();
    }
    // an old saved Classic or Glass look opens in the Zella Voice look, with the colour logo
    for (const theme of ["classic", "glass"]) {
      look(a.email, { admin: { theme }, crm: { theme } });
      const { ctx, p } = await open(browser, a.email, a.route);
      const g = await measure(p, a.side);
      check(`${a.name}: saved ${theme} look -> the Zella Voice look`, g.theme === undefined && g.sidebar === "full", `${g.theme} ${g.sidebar}`);
      check(`${a.name}: saved ${theme} look uses the colour logo`, g.fullSrc.endsWith("zella-voice-logo-sidebar.png"));
      expandedOk(g, `${a.name} saved ${theme}`);
      await ctx.close();
    }
    look(a.email, null);
  }
  await browser.close();
  console.log(fails ? `${fails} FAILED` : "ALL PASSED");
  process.exit(fails ? 1 : 0);
})();
