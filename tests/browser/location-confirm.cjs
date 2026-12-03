// The Locations confirmation pop-up (LocConfirm on the shared ReasonConfirm) in a real browser: a change whose reply is
// lost is titled "Not confirmed" (it may have been saved), and a change the server refused is titled "Not done"
// (UX-10, NN-11). The real component and its real call (zella_location_rename) run in a test only page
// (tests/browser/location-confirm/), served here by Vite from the web app's own packages. No database, no backend:
// the call is answered by this script, and every other outside request is refused (503). Nothing is sent.
//
// Run from the repository root (web/node_modules installed):  node tests/browser/location-confirm.cjs
const { chromium } = require("playwright");
const path = require("path");
const ROOT = path.join(__dirname, "location-confirm");
const WEB = path.join(__dirname, "..", "..", "web");
const PORT = Number(process.env.PORT ?? 5297);

let fails = 0;
const check = (name, ok, detail = "") => { console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? " - " + detail : ""}`); if (!ok) fails++; };

async function serve() {
  const { createServer } = await import(path.join(WEB, "node_modules", "vite", "dist", "node", "index.js"));
  const react = (await import(path.join(WEB, "node_modules", "@vitejs", "plugin-react", "dist", "index.js"))).default;
  // a local stand in address only: the page's Supabase client never reaches a real project
  process.env.VITE_SUPABASE_URL = "https://zlocal.supabase.co";
  process.env.VITE_SUPABASE_PUBLISHABLE_KEY = "sb_publishable_local_test_only";
  const server = await createServer({
    root: ROOT, configFile: false, logLevel: "error", plugins: [react()],
    server: { port: PORT, strictPort: true, host: "127.0.0.1", fs: { allow: [ROOT, WEB] } },
    resolve: { alias: { react: path.join(WEB, "node_modules", "react"), "react-dom": path.join(WEB, "node_modules", "react-dom"),
      "@supabase/supabase-js": path.join(WEB, "node_modules", "@supabase", "supabase-js") } },
  });
  await server.listen();
  return server;
}

// answer: what the rename call gets ("lost": the connection fails; "refused": the server's stable code)
async function run(browser, answer) {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 } });
  const rpcs = [];
  await ctx.route((url) => ["http:", "https:"].includes(url.protocol), async (route) => {
    const url = new URL(route.request().url());
    if (["localhost", "127.0.0.1"].includes(url.hostname)) return route.continue();
    if (url.hostname === "zlocal.supabase.co" && url.pathname === "/rest/v1/rpc/zella_location_rename") {
      rpcs.push(url.pathname);
      if (answer === "lost") return route.abort("failed");
      return route.fulfill({ status: 400, contentType: "application/json", body: JSON.stringify({ code: "P0001", message: "NOT_ALLOWED", details: null, hint: null }) });
    }
    return route.fulfill({ status: 503, contentType: "application/json", body: "{}" });
  });
  const page = await ctx.newPage();
  const errors = []; page.on("pageerror", (e) => errors.push(e.message));
  await page.goto(`http://127.0.0.1:${PORT}/`);
  await page.getByRole("dialog").waitFor();
  await page.getByRole("dialog").locator("input, textarea").first().fill("Owner asked by phone");
  await page.getByRole("button", { name: "Rename" }).click();
  const alert = page.getByRole("alert");
  await alert.waitFor({ timeout: 10000 });
  const title = (await alert.locator("b").first().innerText()).trim();
  const text = (await alert.innerText()).replace(/\s+/g, " ");
  await ctx.close();
  return { title, text, rpcs: rpcs.length, errors, done: false };
}

(async () => {
  const server = await serve();
  const browser = await chromium.launch();
  try {
    const lost = await run(browser, "lost");
    check("a lost reply is titled Not confirmed", lost.title === "Not confirmed", `title "${lost.title}"`);
    check("a lost reply never says nothing was changed", !/Nothing was changed/.test(lost.text), lost.text);
    check("the rename call was made once (lost reply)", lost.rpcs === 1, `${lost.rpcs} calls`);
    const refused = await run(browser, "refused");
    check("a refusal is titled Not done", refused.title === "Not done", `title "${refused.title}"`);
    check("a refusal says nothing was changed", /Nothing was changed/.test(refused.text), refused.text);
    check("the rename call was made once (refusal)", refused.rpcs === 1, `${refused.rpcs} calls`);
    check("no page errors", lost.errors.length + refused.errors.length === 0, [...lost.errors, ...refused.errors].join("; "));
  } finally { await browser.close(); await server.close(); }
  console.log(fails ? `${fails} failed` : "all passed");
  process.exit(fails ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
