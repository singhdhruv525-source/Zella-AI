// Bundles a render-test entry with rolldown (supabase stubbed, CSS left out) and runs it in headless Chrome; returns
// the JSON its <pre id="out"> holds. Returns null when no Chrome is installed (the caller skips, and says so).
import { rolldown } from "rolldown";
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const STUB = fileURLToPath(new URL("./supabaseStub.js", import.meta.url));
export const chrome = ["/usr/bin/google-chrome", "/usr/bin/chromium", "/usr/bin/chromium-browser"].find((p) => existsSync(p)) ?? null;

export async function renderInChrome(entry) {
  if (!chrome) return null;
  const bundle = await rolldown({
    input: entry, platform: "browser",
    resolve: { alias: { "@": fileURLToPath(new URL("../../src", import.meta.url)) } },   // as vite.config.js
    transform: { jsx: { runtime: "automatic" }, define: { "process.env.NODE_ENV": '"production"', "import.meta.env": '{"DEV":false,"PROD":true}' } },
    plugins: [{
      name: "stub",
      resolveId(id) {
        if (id.endsWith(".css")) return "\0zv-empty-css";
        return /(^|\/)supabase(\.js)?$/.test(id) && !id.includes("@supabase") ? STUB : null;
      },
      load(id) { return id === "\0zv-empty-css" ? "export {};" : null; },
    }],
  });
  const { output } = await bundle.generate({ format: "iife" });
  await bundle.close();
  const dir = mkdtempSync(join(tmpdir(), "zv-render-"));
  try {
    writeFileSync(join(dir, "index.html"), `<!doctype html><html><body><script>${output[0].code.replaceAll("</script", "<\\/script")}</script></body></html>`);
    const html = execFileSync(chrome, ["--headless=new", "--no-sandbox", "--disable-gpu", `--user-data-dir=${join(dir, "profile")}`,
      "--virtual-time-budget=20000", "--dump-dom", `file://${join(dir, "index.html")}`], { encoding: "utf8", timeout: 60000, stdio: ["ignore", "pipe", "ignore"] });
    const m = html.match(/<pre id="out">([\s\S]*?)<\/pre>/);
    if (!m) throw new Error("the page did not finish rendering");
    return JSON.parse(m[1].replaceAll("&quot;", '"').replaceAll("&amp;", "&").replaceAll("&lt;", "<").replaceAll("&gt;", ">").replaceAll("&#39;", "'"));
  } finally { rmSync(dir, { recursive: true, force: true }); }
}
