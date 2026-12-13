// The appearance module must load (`current` is normalised at import time), and a choice saved before the Classic and
// Glass looks were removed (D-283) must give the Zella Voice look: the old theme, picture, dimming and palette are
// dropped, and only the sidebar choice is kept.
import test from "node:test";
import assert from "node:assert/strict";
import { createServer } from "vite";

test("appearance.js loads, and an old saved look gives the Zella Voice look", async () => {
  process.env.VITE_SUPABASE_URL ??= "https://abcd.supabase.co";
  process.env.VITE_SUPABASE_PUBLISHABLE_KEY ??= "fake-test-publishable-key";
  const server = await createServer({ server: { middlewareMode: true }, appType: "custom", logLevel: "silent" });
  try {
    const m = await server.ssrLoadModule("/src/appearance.js");
    const old = { background: "lounge", customUrl: "https://abcd.supabase.co/storage/v1/object/public/brand-assets/user/u/p.jpg", dim: 35, matchPicture: true, palette: null };
    for (const theme of ["classic", "glass", "zella", "something-else", undefined]) {
      assert.deepEqual(m.normaliseAppearance({ theme, ...old }), { sidebar: null }, String(theme));
      assert.equal(m.sidebarMode(m.normaliseAppearance({ theme, ...old })), "full", `${theme}: the full sidebar list`);
    }
    // Glass used to fold the sidebar into a dock by default; a person's own sidebar choice is kept
    assert.deepEqual(m.normaliseAppearance({ theme: "glass", sidebar: "compact" }), { sidebar: "compact" });
    assert.deepEqual(m.normaliseAppearance({ theme: "classic", sidebar: "full" }), { sidebar: "full" });
    assert.deepEqual(m.normaliseAppearance({ sidebar: "floating" }), { sidebar: null }, "an unknown sidebar value");
    for (const bad of [null, undefined, "glass", 7, []]) assert.deepEqual(m.normaliseAppearance(bad), { sidebar: null }, String(bad));
    assert.deepEqual(m.DEFAULT_APPEARANCE, { sidebar: null });
    assert.equal(m.getAppearance().sidebar, null, "nothing stored: the default");
    for (const gone of ["BACKGROUNDS", "isOwnPicture", "paletteFromPixels", "activePalette", "wallpaperUrl", "prepareBackground"]) assert.equal(m[gone], undefined, gone);
  } finally { await server.close(); }
});
