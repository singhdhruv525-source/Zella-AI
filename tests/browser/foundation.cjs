// Test only: the shadcn foundation reference page (/dev/components, development builds only) in a real browser, in
// the Zella Voice look (the one look, D-283) at 360 and 1280 px, and with an old saved Classic or Glass look. Needs the
// Vite dev server (cd web && npx vite --port 5191) and axe-core
// (npm ci --prefix tests/browser). No backend is used. Usage: APP=http://localhost:5191 node tests/browser/foundation.cjs [shots]
const { chromium, open, shot, APP } = require("./lib/session.cjs");
const { loadAxe, runAxe } = require("./axe.cjs");

const out = [];
const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x !== "" ? ": " + x : ""}`);
const SIZES = [[360, 800], [1280, 900]];
const BLOCKS = ["page-header", "status-badges", "state-views", "data-table", "form-fields", "app-shell"];
const URL_ = APP + "/dev/components";

// "zella" when the page shows the Zella Voice look: no look attribute on <html>, nothing left of a background picture,
// and the look's palette on the signed-in frame's tokens (paper, midnight, Geist); otherwise what differs.
const LOOK = () => {
  const html = document.documentElement, c = getComputedStyle(html);
  const v = (n) => c.getPropertyValue(n).trim().toUpperCase();
  const off = [];
  if ("zellaTheme" in html.dataset) off.push(`data-zella-theme=${html.dataset.zellaTheme}`);
  if (html.style.getPropertyValue("--zella-wallpaper")) off.push("a background picture");
  if (document.getElementById("zella-palette")) off.push("a picture palette");
  if (v("--zella-bg") !== "#FAFAF7") off.push(`--zella-bg ${v("--zella-bg")}`);
  if (v("--zella-primary") !== "#0B0F1A") off.push(`--zella-primary ${v("--zella-primary")}`);
  if (!/^"?GEIST/.test(v("--zella-font"))) off.push(`--zella-font ${v("--zella-font")}`);
  return off.length ? off.join(", ") : "zella";
};

(async () => {
  const browser = await chromium.launch();
  const axe = loadAxe();
  const shots = process.argv.includes("shots");
  try {
    {
      for (const [w, h] of SIZES) {
        const tag = `${w}px`;
        const { ctx, page, errors } = await open(browser, { width: w, height: h });
        const res = await page.goto(URL_).catch((e) => ({ status: () => String(e.message).slice(0, 80) }));
        await page.locator('[data-block="app-shell"]').waitFor({ timeout: 20000 }).catch(() => {});
        const applied = await page.evaluate(LOOK);
        check(`${tag} the Zella Voice look, with no look attribute`, applied === "zella", applied);
        const seen = [];
        for (const b of BLOCKS) if (await page.locator(`[data-block="${b}"]`).first().isVisible().catch(() => false)) seen.push(b);
        check(`${tag} renders`, errors.length === 0 && seen.length === BLOCKS.length, `${seen.length}/${BLOCKS.length} blocks, status ${res?.status?.()}, errors ${errors.slice(0, 2).join(" | ")}`);
        // Without Tailwind's page reset, shadcn parts would show the browser's own defaults: a grey bevelled border on
        // every button and bullets on every menu list. The scoped reset must clear them.
        const defaults = await page.evaluate(() => {
          const bad = [];
          for (const el of document.querySelectorAll('[data-slot="sidebar-menu-button"], [data-block="data-table"] th button, [data-slot="button"][data-variant="ghost"]')) {
            const c = getComputedStyle(el);
            if (parseFloat(c.borderTopWidth) > 0 && c.borderTopStyle !== "solid") bad.push(`border ${c.borderTopStyle} on ${el.textContent.trim().slice(0, 20)}`);
            if (el.matches('[data-slot="sidebar-menu-button"], th button') && parseFloat(c.borderTopWidth) > 0) bad.push(`border on ${el.textContent.trim().slice(0, 20)}`);
          }
          for (const ul of document.querySelectorAll('[data-slot="sidebar-menu"]')) if (getComputedStyle(ul).listStyleType !== "none") bad.push("bullets on the menu");
          for (const li of document.querySelectorAll('[data-slot="sidebar-menu-item"]')) { const c = getComputedStyle(li); if (c.display === "list-item" && c.listStyleType !== "none") { bad.push("bullets on menu items"); break; } }
          return bad;
        });
        check(`${tag} browser defaults cleared`, defaults.length === 0, [...new Set(defaults)].slice(0, 4).join("; "));
        // the scoped reset must not reach content inside the frame: a plain link still looks like a link (WCAG 1.4.1)
        const link = await page.evaluate(() => {
          const a = document.querySelector('[data-check="plain-link"]'), p = a?.parentElement;
          if (!a) return "missing";
          const ca = getComputedStyle(a), cp = getComputedStyle(p);
          return ca.textDecorationLine.includes("underline") || ca.color !== cp.color ? "ok" : `looks like text (${ca.color}, ${ca.textDecorationLine})`;
        });
        check(`${tag} plain link keeps its look`, link === "ok", link);
        // The look's rules, in every look: buttons take the look's control corner (the kit's 10px in the Zella Voice
        // look, D-282), page headings use the look's display face, the selected menu item stands out, cards carry the
        // look's shadow, controls are drawn with the strong line.
        const brand = await page.evaluate(() => {
          const bad = [];
          // buttons take the look's control corner
          const corner = getComputedStyle(document.documentElement).getPropertyValue("--zella-radius-control").trim();
          if (!corner) bad.push("no --zella-radius-control token");
          for (const b of document.querySelectorAll('[data-block] [data-slot="button"]')) {
            if (!b.offsetParent) continue;
            const r = parseFloat(getComputedStyle(b).borderTopLeftRadius), h = b.getBoundingClientRect().height;
            const want = corner.endsWith("px") && parseFloat(corner) >= 999 ? h / 2 : parseFloat(corner);
            if (!(Math.abs(Math.min(r, h / 2) - Math.min(want, h / 2)) <= 1)) { bad.push(`button corner ${r}px, look wants ${corner} ("${b.textContent.trim().slice(0, 16)}")`); break; }
          }
          // the Zella Voice look is the owner's shadcn UI Kit look (D-282): the kit's 10px corner
          if (corner !== "10px") bad.push(`Zella Voice buttons are not the kit's 10px corner (${corner})`);
          const h1 = document.querySelector('[data-block="page-header"] h1');
          const display = getComputedStyle(document.documentElement).getPropertyValue("--zella-display").trim();
          if (display && !getComputedStyle(h1).fontFamily.includes(display.split(",")[0].replace(/"/g, ""))) bad.push("page heading not in the display face");
          const active = document.querySelector('[data-slot="sidebar-menu-button"][data-active="true"]');
          // the selected item stands out from the menu by its background (and the look's side marker, if it has one)
          const menuBg = getComputedStyle(document.querySelector('[data-slot="sidebar-inner"]') ?? document.body).backgroundColor;
          if (active && getComputedStyle(active).backgroundColor === menuBg) bad.push("selected menu item doesn't stand out");
          const table = document.querySelector('[data-block="data-table"] section');
          if (table && getComputedStyle(table).boxShadow === "none") bad.push("table card has no shadow");
          const input = document.querySelector('[data-block="form-fields"] [data-slot="input"]');
          const strong = getComputedStyle(document.documentElement).getPropertyValue("--zella-border-strong").trim();
          const probe = document.createElement("span"); probe.style.color = strong; document.body.append(probe);
          const strongRgb = getComputedStyle(probe).color; probe.remove();
          if (input && !input.getAttribute("aria-invalid") && getComputedStyle(input).borderTopColor !== strongRgb) bad.push("input not drawn with the strong line");
          return bad;
        });
        check(`${tag} Zella Voice look`, brand.length === 0, brand.join("; "));
        const v = await runAxe(page, axe);
        check(`${tag} axe clean`, v.length === 0, v.map((x) => `${x.id}(${x.n}) ${x.sample[0] ?? ""}`).join("; "));
        check(`${tag} no sideways scroll`, await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1),
          String(await page.evaluate(() => document.documentElement.scrollWidth)));
        if (w === 1280) {
          // table states: each has its own words, and an error never reads as "No ..." or "Nothing ..."
          const txt = async (s) => (await page.locator(`[data-block="data-table"] [data-example="${s}"]`).first().innerText().catch(() => "")).trim();
          const [loading, error, empty] = [await txt("loading"), await txt("error"), await txt("empty")];
          check(`${tag} table states`, /loading/i.test(loading) && /couldn't load/i.test(error) && !/^(no|nothing)\b/i.test(error) && empty.length > 0 && empty !== error,
            JSON.stringify({ loading: loading.slice(0, 30), error: error.slice(0, 40), empty: empty.slice(0, 30) }));
          // dialog focus: Tab stays inside, Escape closes only the top layer, focus returns to the opener
          try {
          const opener = page.locator('[data-open="sheet"]');
          await opener.click({ timeout: 3000 }); await page.waitForTimeout(300);
          await page.locator('[data-open="dialog"]').click({ timeout: 3000 }); await page.waitForTimeout(300);
          let inside = true;
          for (let i = 0; i < 8; i++) { await page.keyboard.press("Tab"); inside &&= await page.evaluate(() => !!document.activeElement?.closest('[role="dialog"][data-layer="dialog"]')); }
          await page.keyboard.press("Escape");
          await page.locator('[role="dialog"][data-layer="dialog"]').waitFor({ state: "detached", timeout: 3000 }).catch(() => {});
          const sheetOpen = await page.locator('[role="dialog"][data-layer="sheet"]').isVisible().catch(() => false);
          const dialogOpen = await page.locator('[role="dialog"][data-layer="dialog"]').isVisible().catch(() => false);
          const backOnDialogOpener = await page.evaluate(() => document.activeElement?.dataset?.open === "dialog");
          // the sheet is still open: its close button and surface (UX-19 touch size; floating surfaces never see-through)
          const sheet = await page.evaluate(() => {
            const s = document.querySelector('[role="dialog"][data-layer="sheet"]');
            const close = s?.querySelector('button:has(.ba-icon), [data-slot="sheet-close"]');
            const r = close?.getBoundingClientRect();
            const bg = s ? getComputedStyle(s).backgroundColor : "";
            const n = bg.match(/-?[\d.]+/g) ?? [];
            const alpha = bg === "transparent" ? 0 : n.length >= 4 ? Number(n[n.length - 1]) : n.length ? 1 : 0;
            return { close: r ? Math.min(r.width, r.height) : 0, alpha };
          });
          check(`${tag} close button size`, sheet.close >= 44, `${sheet.close}px`);
          check(`${tag} sheet surface solid`, sheet.alpha >= 0.9, String(sheet.alpha));
          await page.keyboard.press("Escape");
          // focus returns when the sheet's exit animation ends: wait for the layer to go, never a fixed time
          await page.locator('[role="dialog"][data-layer="sheet"]').waitFor({ state: "detached", timeout: 3000 }).catch(() => {});
          const backOnSheetOpener = await page.evaluate(() => document.activeElement?.dataset?.open === "sheet");
          check(`${tag} dialog focus`, inside && sheetOpen && !dialogOpen && backOnDialogOpener && backOnSheetOpener,
            JSON.stringify({ inside, sheetOpen, dialogOpen, backOnDialogOpener, backOnSheetOpener }));
          } catch (e) { check(`${tag} dialog focus`, false, String(e.message).split("\n")[0]); }
        }
        if (shots) { await page.goto(URL_); await page.locator('[data-block="app-shell"]').waitFor(); await page.waitForTimeout(300); await shot(page, `foundation/zella-${w}`); }
        await ctx.close();
      }
    }
    // a look saved before Classic and Glass were removed opens in the Zella Voice look, with the person's sidebar choice
    for (const [theme, sidebar] of [["classic", null], ["glass", "compact"]]) {
      const { ctx, page, errors } = await open(browser, { width: 1280, height: 900, stored: { theme, background: "lounge", customUrl: null, dim: 35, sidebar, matchPicture: true, palette: null } });
      await page.goto(URL_); await page.locator('[data-block="app-shell"]').waitFor({ timeout: 20000 }).catch(() => {});
      const got = await page.evaluate(LOOK);
      const side = await page.evaluate(() => document.documentElement.dataset.zellaSidebar);
      const kept = await page.evaluate(() => JSON.parse(localStorage.getItem("zella.appearance.admin") ?? "null")?.pref);
      check(`a saved ${theme} look opens in the Zella Voice look`, got === "zella" && side === (sidebar ?? "full") && errors.length === 0 && JSON.stringify(kept) === JSON.stringify({ sidebar }),
        JSON.stringify({ got, side, kept, errors: errors.slice(0, 1) }));
      await ctx.close();
    }
    // reduced motion: open the dialog (its enter animation) and confirm nothing animates
    const { ctx, page } = await open(browser, { width: 1280, height: 900, reducedMotion: "reduce" });
    await page.goto(URL_); await page.waitForTimeout(500);
    await page.locator('[data-open="sheet"]').click().catch(() => {});
    const running = await page.evaluate(() => document.getAnimations().filter((a) => a.playState === "running").length);
    check("reduced motion: no running animations", running === 0, String(running));
    // stronger than the page-wide rule that shortens animations: the parts must not ask for one at all
    const named = await page.evaluate(() => getComputedStyle(document.querySelector('[role="dialog"][data-layer="sheet"]') ?? document.body).animationName);
    check("reduced motion: the sheet asks for no animation", named === "none", named);
    await ctx.close();
  } finally {
    await browser.close();
  }
  console.log(out.join("\n"));
  const failed = out.filter((l) => l.startsWith("FAIL")).length;
  console.log(`\n${out.length - failed} passed, ${failed} failed`);
  process.exit(failed ? 1 : 0);
})();
