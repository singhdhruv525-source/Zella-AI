// The CRM's look, chosen by each person in Customize (owner approved 22 Dec 2026; docs/DESIGN_SYSTEM.md, Themes): the
// UI Kit's 17 theme colors and chart colors, fonts, scale, radius, content width and sidebar style. Only names live here:
// every value is in styles/tokens.css, matched by data-crm-* attributes on <html>. The choice is kept with the person's
// other appearance settings (appearance.js). No attributes means Zella Voice's own look.
import { useLayoutEffect } from "react";

// Dark is built and passes the contrast test, but the CRM's older pages still have fixed light colors (the list is in
// docs/DESIGN_SYSTEM.md, Dark mode). Until each is done, dark isn't offered and a saved dark choice shows light.
export const DARK_READY = false;

export const COLORS = [["default", "Default"], ["red", "Red"], ["orange", "Orange"], ["amber", "Amber"], ["yellow", "Yellow"], ["lime", "Lime"], ["green", "Green"], ["emerald", "Emerald"], ["teal", "Teal"],
  ["cyan", "Cyan"], ["sky", "Sky"], ["blue", "Blue"], ["indigo", "Indigo"], ["violet", "Violet"], ["purple", "Purple"], ["fuchsia", "Fuchsia"], ["pink", "Pink"], ["rose", "Rose"]];
export const CHART_COLORS = COLORS;
export const FONTS = [["default", "Default"], ["inter", "Inter"], ["roboto", "Roboto"], ["poppins", "Poppins"], ["montserrat", "Montserrat"], ["pt-sans", "PT Sans"], ["overpass-mono", "Overpass Mono"]];
export const DISPLAY_FONTS = [["default", "Default"], ["geist", "Geist"], ["montserrat", "Montserrat"], ["poppins", "Poppins"], ["plus-jakarta-sans", "Plus Jakarta Sans"], ["outfit", "Outfit"], ["kumbh-sans", "Kumbh Sans"], ["hedvig-letters-serif", "Hedvig Letters Serif"]];
export const SCALES = ["none", "sm", "lg"];
export const RADII = ["none", "sm", "md", "lg", "xl"];

// Zella Voice's own look: the content in a centered column beside a full height sidebar that folds to icons.
export const DEFAULT_LOOK = { color: "default", chart: "default", font: "default", display: "default", scale: "none", radius: "", mode: "light", layout: "centered", collapse: "icon", variant: "sidebar" };
const keys = (list) => list.map(([k]) => k);
const CHOICES = {
  color: keys(COLORS), chart: keys(CHART_COLORS), font: keys(FONTS), display: keys(DISPLAY_FONTS), scale: SCALES, radius: ["", ...RADII],
  mode: ["light", "dark"], layout: ["full", "centered"], collapse: ["icon", "offcanvas"], variant: ["inset", "sidebar", "floating"],
};

// A saved look, checked field by field against the choices; anything missing or unknown is the default.
export function normaliseLook(saved) {
  const look = Object.fromEntries(Object.entries(CHOICES).map(([k, all]) => [k, saved && typeof saved === "object" && all.includes(saved[k]) ? saved[k] : DEFAULT_LOOK[k]]));
  if (!DARK_READY) look.mode = "light";
  return look;
}
export const isDefaultLook = (look) => Object.keys(DEFAULT_LOOK).every((k) => look[k] === DEFAULT_LOOK[k]);

// The attributes <html> gets for a look: only the choices that differ from Zella Voice's own.
export function lookAttributes(look) {
  return Object.fromEntries(["color", "chart", "font", "display", "scale", "radius", "mode"].filter((k) => look[k] !== DEFAULT_LOOK[k]).map((k) => [k, look[k]]));
}

const WEIGHTS = { "pt-sans": "wght@400;700", poppins: "wght@400;500;600;700", "hedvig-letters-serif": null };
// The one stylesheet a font needs, or null for the fonts every page already has.
export function fontHref(key) {
  const name = [...FONTS, ...DISPLAY_FONTS].find(([k]) => k === key)?.[1];
  if (key === "default" || key === "geist" || !name) return null;
  const weights = key in WEIGHTS ? WEIGHTS[key] : "wght@400..700";
  return `https://fonts.googleapis.com/css2?family=${name.replace(/ /g, "+")}${weights ? `:${weights}` : ""}&display=swap`;
}
function loadFont(key) {
  const href = fontHref(key);
  if (!href || document.querySelector(`link[data-crm-font-file="${key}"]`)) return;
  const link = Object.assign(document.createElement("link"), { rel: "stylesheet", href });
  link.dataset.crmFontFile = key;
  document.head.append(link);
}

// Used once, by the signed in CRM workspace: puts the look on <html> while it is on screen and takes it off when it
// leaves (signing out, another app), so sign in, sign up, customer pages and the admin dashboard never have a theme.
export function useCrmLook(look) {
  const wanted = JSON.stringify(lookAttributes(look));
  useLayoutEffect(() => {
    const root = document.documentElement, attrs = Object.entries(JSON.parse(wanted));
    for (const [k, v] of attrs) {
      root.setAttribute(`data-crm-${k}`, v);
      if (k === "font" || k === "display") loadFont(v);
    }
    return () => { for (const [k] of attrs) root.removeAttribute(`data-crm-${k}`); };
  }, [wanted]);
}
