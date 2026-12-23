import { useSyncExternalStore } from "react";
import { supabase } from "./supabase";
import { isDefaultLook, normaliseLook } from "./crmLook";

// Personal appearance of Zella Voice: whether the sidebar is a slim dock or the full list and, in the CRM, the look the
// person picked in Customize (`look`, crmLook.js; D-357). Without one it is the Zella Voice look (D-283); the older Classic and Glass looks, their background pictures and the picture's colours were
// removed with the setting that chose them. Each person has their own choice, and the admin dashboard and the CRM each
// have their own (changing one never changes the other). It is kept on the person's sign-in account (auth user
// metadata, `zella_appearance: { admin, crm }`) so it follows them to any device, with a copy in this browser, tagged
// with who it belongs to, so the page opens with the right sidebar before sign-in finishes; when someone else signs in
// on the same browser they get their own choice (or the default), never the previous person's. Nothing here needs a
// database table.
//
// Applied as one attribute on <html> (data-zella-sidebar); styles/sidebar-dock.css does the rest. A choice saved
// before the looks were removed (theme, background picture, dimming, colours from the picture) is ignored, and is
// dropped from this browser's copy at start-up and from the account at the next save. The CRM's look is only stored here:
// the signed in workspace puts it on the page (useCrmLook), so no other page ever has a theme.

export const DEFAULT_APPEARANCE = { sidebar: null };
// Which app this page is: the CRM lives under /app (and /welcome); everything else is the admin dashboard.
export const APP_SCOPE = typeof window !== "undefined" && /^\/(app|welcome|pay)(\/|$)/.test(window.location.pathname) ? "crm" : "admin";
const STORE_KEY = `zella.appearance.${APP_SCOPE}`;
const listeners = new Set();
const local = readLocal();
let owner = local?.user ?? null;   // whose choice this is (a user id), once sign-in is known
// The choice in this browser has changes the account hasn't confirmed yet (a save waiting, failed, or cut off by a
// reload). Kept with the local copy, so the next page load sends it instead of taking the account's older one.
let unsynced = local?.unsynced === true;
let current = normaliseAppearance(local?.pref);

// Only the sidebar choice and a CRM look are kept, each checked; anything else (an old theme such as "classic" or
// "glass", a background picture, dimming, a palette) is dropped, so an old saved value always gives the Zella Voice look.
export function normaliseAppearance(p) {
  const sidebar = p && typeof p === "object" ? p.sidebar : null;
  const look = normaliseLook(p?.look);
  return { sidebar: ["compact", "full"].includes(sidebar) ? sidebar : null, ...(isDefaultLook(look) ? {} : { look }) };
}

function readLocal() {
  try {
    window.localStorage.removeItem("zella.appearance");   // the first version's copy, shared by both apps and every person
    const v = JSON.parse(window.localStorage.getItem(STORE_KEY) ?? "null");
    return v && typeof v === "object" && "pref" in v ? v : null;
  } catch { return null; }
}
function writeLocal(p) {
  try { window.localStorage.setItem(STORE_KEY, JSON.stringify({ user: owner, pref: p, unsynced })); } catch { /* private window: the account copy still works */ }
}

// This app's part of what the account holds. The first version kept one choice for both apps: it is the starting point
// for each until the person changes that app's choice.
function scopedFromAccount(saved) {
  if (!saved || typeof saved !== "object") return null;
  if ("admin" in saved || "crm" in saved) return saved[APP_SCOPE] ?? null;
  return "theme" in saved || "sidebar" in saved ? saved : null;
}

// The full list unless the person chose the dock.
export const sidebarMode = (p) => p.sidebar ?? "full";

function apply(p) {
  if (typeof document === "undefined") return;
  document.documentElement.dataset.zellaSidebar = sidebarMode(p);
}

function set(next, { save = true } = {}) {
  const changed = JSON.stringify(normaliseAppearance(next)) !== JSON.stringify(current);
  current = normaliseAppearance(next);
  writeLocal(current);
  apply(current);
  listeners.forEach((l) => l());
  if (save && changed) saveToAccount(current);
}

// Whether the choice on screen is saved to the account: "saved" (or nothing changed yet), "pending" (waiting a moment
// in case another change follows), "saving", or "failed" with the reason. The settings page shows it, with a retry.
let saveState = { status: "saved", error: "" };
const saveListeners = new Set();
function setSaveState(next) { saveState = next; saveListeners.forEach((l) => l()); }
export function useAppearanceSave() {
  return useSyncExternalStore((l) => { saveListeners.add(l); return () => saveListeners.delete(l); }, () => saveState, () => saveState);
}

let saveTimer = null;
let saveRun = 0;
// account writes run one at a time, in order, so a slower older write never lands after a newer one
let writing = Promise.resolve();
function saveToAccount(p, { now = false } = {}) {
  clearTimeout(saveTimer);
  if (!owner) return;   // not signed in yet: only this browser keeps it
  unsynced = true;
  saveRun++;   // a save already on its way is now stale: it can't mark this newer choice saved (CodeAnt on #809)
  writeLocal(current);
  setSaveState({ status: "pending", error: "" });
  // quick changes in a row: only the last one is saved
  const run = saveRun;
  saveTimer = setTimeout(() => { saveTimer = null; writing = writing.then(() => writeAccount({ ...p }, run)); }, now ? 0 : 600);
}

async function writeAccount(p, run) {
  if (run !== saveRun) return;   // a newer change came while this one waited its turn
  setSaveState({ status: "saving", error: "" });
  try {
    // The account's current copy, fresh from the server (not this tab's cached one): the other app may have just
    // saved its own choice in another tab, and that must be written back.
    const { data, error: readError } = await supabase.auth.getUser();
    if (readError) throw readError;
    const user = data.user;
    if (!user || user.id !== owner) {   // signed out or someone else signed in meanwhile: never save into their account
      if (run === saveRun) setSaveState({ status: "saved", error: "" });
      return;
    }
    const saved = user.user_metadata?.zella_appearance;
    // the other app's choice is written back, without the removed looks' values (from the first version's single
    // choice if that is all there is)
    const other = APP_SCOPE === "crm" ? "admin" : "crm";
    const theirs = saved && ("admin" in saved || "crm" in saved) ? saved[other] : saved && ("theme" in saved || "sidebar" in saved) ? saved : null;
    const both = { [APP_SCOPE]: p };
    if (theirs) both[other] = normaliseAppearance(theirs);
    if (run !== saveRun) return;   // replaced while it read: the newer change writes instead
    const { error } = await supabase.auth.updateUser({ data: { zella_appearance: both } });
    if (error) throw error;
    if (run !== saveRun) return;   // a newer change is on its way; it reports for itself
    unsynced = false;
    writeLocal(current);
    setSaveState({ status: "saved", error: "" });
  } catch (err) {
    if (run !== saveRun) return;
    setSaveState({ status: "failed", error: err?.message || "The connection failed." });
  }
}

// Saves the choice on screen again after a failure.
export function retryAppearanceSave() { saveToAccount(current, { now: true }); }

// Leaving the page while a change waits: save it now rather than lose it.
if (typeof document !== "undefined") {
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden" && saveTimer) saveToAccount(current, { now: true });
  });
}

export function getAppearance() { return current; }
export function updateAppearance(patch) { set({ ...current, ...patch }); }
// The CRM look (Customize): one or more choices changed, the rest kept.
export const lookOf = (p) => normaliseLook(p?.look);
export function updateLook(patch) { set({ ...current, look: { ...lookOf(current), ...patch } }); }
export function resetAppearance() { set({ ...DEFAULT_APPEARANCE }); }

export function useAppearance() {
  return useSyncExternalStore((l) => { listeners.add(l); return () => listeners.delete(l); }, () => current, () => current);
}

// Called once at start-up: the browser's copy first, then the signed-in person's own choice from their account.
export function startAppearance() {
  apply(current);
  if (local) writeLocal(current);   // drops an old look (theme, picture) from this browser's copy
  supabase.auth.onAuthStateChange((event, session) => {
    if (event === "SIGNED_OUT") {
      clearTimeout(saveTimer); saveTimer = null; saveRun++; unsynced = false;
      owner = null; set({ ...DEFAULT_APPEARANCE }, { save: false }); setSaveState({ status: "saved", error: "" }); return;
    }
    const user = session?.user;
    if (!user) return;
    const mine = scopedFromAccount(user.user_metadata?.zella_appearance);
    if (user.id !== owner) {
      // someone else (or the first time this browser learns who it is): their own choice, or the default
      clearTimeout(saveTimer); saveTimer = null; saveRun++; unsynced = false;
      owner = user.id;
      set(mine ?? { ...DEFAULT_APPEARANCE }, { save: false });
      setSaveState({ status: "saved", error: "" });
      return;
    }
    // the same person, maybe changed on another device: the account's choice
    // A change still waiting to be saved here wins over the account's older copy; one left over from the last visit
    // (cut off by a reload, or failed) is sent now.
    if (saveTimer || saveState.status === "saving" || saveState.status === "failed") return;
    if (unsynced) { saveToAccount(current, { now: true }); return; }
    const next = mine && normaliseAppearance(mine);
    if (next && JSON.stringify(next) !== JSON.stringify(current)) set(next, { save: false });
  });
}
