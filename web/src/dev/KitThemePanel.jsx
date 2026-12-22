// Mock-up only (owner, 22 Dec 2026: "only the theme colour pallet should be exact"): the UI Kit's own "Customize" panel,
// word for word and in its order, working on the CRM common base mock-ups. The palettes are the kit's: Tailwind's 17
// colors, shade 600 for the theme color and shades 600 to 200 for the five chart colors. The values stay in this file
// until the owner approves; a real build puts them in styles/tokens.css. "Default" is Zella Voice's own look.
import { createContext, useContext, useEffect, useState } from "react";
import { ToggleGroup } from "radix-ui";
import { Drawer as DrawerPrimitive } from "vaul";
import { Button } from "@/components/ui/button";
import { Drawer, DrawerDescription, DrawerFooter, DrawerHeader, DrawerPortal, DrawerTitle, DrawerTrigger } from "@/components/ui/drawer";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { useSidebar } from "@/components/ui/sidebar";
import { Icon } from "@/Icon";

// [value, name, [600, 500, 400, 300, 200]]
const COLORS = [
  ["red", "Red", ["oklch(57.7% 0.245 27.325)", "oklch(63.7% 0.237 25.331)", "oklch(70.4% 0.191 22.216)", "oklch(80.8% 0.114 19.571)", "oklch(88.5% 0.062 18.334)"]],
  ["orange", "Orange", ["oklch(64.6% 0.222 41.116)", "oklch(70.5% 0.213 47.604)", "oklch(75% 0.183 55.934)", "oklch(83.7% 0.128 66.29)", "oklch(90.1% 0.076 70.697)"]],
  ["amber", "Amber", ["oklch(66.6% 0.179 58.318)", "oklch(76.9% 0.188 70.08)", "oklch(82.8% 0.189 84.429)", "oklch(87.9% 0.169 91.605)", "oklch(92.4% 0.12 95.746)"]],
  ["yellow", "Yellow", ["oklch(68.1% 0.162 75.834)", "oklch(79.5% 0.184 86.047)", "oklch(85.2% 0.199 91.936)", "oklch(90.5% 0.182 98.111)", "oklch(94.5% 0.129 101.54)"]],
  ["lime", "Lime", ["oklch(64.8% 0.2 131.684)", "oklch(76.8% 0.233 130.85)", "oklch(84.1% 0.238 128.85)", "oklch(89.7% 0.196 126.665)", "oklch(93.8% 0.127 124.321)"]],
  ["green", "Green", ["oklch(62.7% 0.194 149.214)", "oklch(72.3% 0.219 149.579)", "oklch(79.2% 0.209 151.711)", "oklch(87.1% 0.15 154.449)", "oklch(92.5% 0.084 155.995)"]],
  ["emerald", "Emerald", ["oklch(59.6% 0.145 163.225)", "oklch(69.6% 0.17 162.48)", "oklch(76.5% 0.177 163.223)", "oklch(84.5% 0.143 164.978)", "oklch(90.5% 0.093 164.15)"]],
  ["teal", "Teal", ["oklch(60% 0.118 184.704)", "oklch(70.4% 0.14 182.503)", "oklch(77.7% 0.152 181.912)", "oklch(85.5% 0.138 181.071)", "oklch(91% 0.096 180.426)"]],
  ["cyan", "Cyan", ["oklch(60.9% 0.126 221.723)", "oklch(71.5% 0.143 215.221)", "oklch(78.9% 0.154 211.53)", "oklch(86.5% 0.127 207.078)", "oklch(91.7% 0.08 205.041)"]],
  ["sky", "Sky", ["oklch(58.8% 0.158 241.966)", "oklch(68.5% 0.169 237.323)", "oklch(74.6% 0.16 232.661)", "oklch(82.8% 0.111 230.318)", "oklch(90.1% 0.058 230.902)"]],
  ["blue", "Blue", ["oklch(54.6% 0.245 262.881)", "oklch(62.3% 0.214 259.815)", "oklch(70.7% 0.165 254.624)", "oklch(80.9% 0.105 251.813)", "oklch(88.2% 0.059 254.128)"]],
  ["indigo", "Indigo", ["oklch(51.1% 0.262 276.966)", "oklch(58.5% 0.233 277.117)", "oklch(67.3% 0.182 276.935)", "oklch(78.5% 0.115 274.713)", "oklch(87% 0.065 274.039)"]],
  ["violet", "Violet", ["oklch(54.1% 0.281 293.009)", "oklch(60.6% 0.25 292.717)", "oklch(70.2% 0.183 293.541)", "oklch(81.1% 0.111 293.571)", "oklch(89.4% 0.057 293.283)"]],
  ["purple", "Purple", ["oklch(55.8% 0.288 302.321)", "oklch(62.7% 0.265 303.9)", "oklch(71.4% 0.203 305.504)", "oklch(82.7% 0.119 306.383)", "oklch(90.2% 0.063 306.703)"]],
  ["fuchsia", "Fuchsia", ["oklch(59.1% 0.293 322.896)", "oklch(66.7% 0.295 322.15)", "oklch(74% 0.238 322.16)", "oklch(83.3% 0.145 321.434)", "oklch(90.3% 0.076 319.62)"]],
  ["pink", "Pink", ["oklch(59.2% 0.249 0.584)", "oklch(65.6% 0.241 354.308)", "oklch(71.8% 0.202 349.761)", "oklch(82.3% 0.12 346.018)", "oklch(89.9% 0.061 343.231)"]],
  ["rose", "Rose", ["oklch(58.6% 0.253 17.585)", "oklch(64.5% 0.246 16.439)", "oklch(71.2% 0.194 13.428)", "oklch(81% 0.117 11.638)", "oklch(89.2% 0.058 10.001)"]],
];
// Zella Voice's own chart colors, dark to light, for "Default"
const ZELLA_CHART = ["var(--zella-primary)", "var(--zella-text-secondary)", "var(--zella-border-strong)", "var(--zella-border)", "var(--zella-subtle)"];

const FONTS = [["default", "Default"], ["inter", "Inter"], ["roboto", "Roboto"], ["poppins", "Poppins"], ["montserrat", "Montserrat"], ["pt-sans", "PT Sans"], ["overpass-mono", "Overpass Mono"]];
const DISPLAY_FONTS = [["default", "Default"], ["geist", "Geist"], ["montserrat", "Montserrat"], ["poppins", "Poppins"], ["plus-jakarta-sans", "Plus Jakarta Sans"], ["outfit", "Outfit"], ["kumbh-sans", "Kumbh Sans"], ["hedvig-letters-serif", "Hedvig Letters Serif"]];
const FONT_CSS = "https://fonts.googleapis.com/css2?family=Roboto:wght@400..700&family=Poppins:wght@400;500;600;700&family=Montserrat:wght@400..700&family=PT+Sans:wght@400;700&family=Overpass+Mono:wght@400..700&family=Plus+Jakarta+Sans:wght@400..700&family=Outfit:wght@400..700&family=Kumbh+Sans:wght@400..700&family=Hedvig+Letters+Serif&display=swap";
const familyOf = (list, v) => (v === "default" ? undefined : `"${list.find(([k]) => k === v)[1]}", system-ui, sans-serif`);

const RADIUS = { none: 0, sm: 4.8, md: 8, lg: 16, xl: 24 }; // the kit's 0, .3, .5, 1 and 1.5rem at its 16px root
// The kit's own steps against its defaults, on our type scale: text-lg, text-base, text-sm and the spacing unit
const SCALE = { sm: { lg: 1.05 / 1.125, base: 0.85, sm: 0.75 / 0.875, space: 0.222222 / 0.25 }, lg: { lg: 1.55 / 1.125, base: 1.35, sm: 1 / 0.875, space: 0.262222 / 0.25 } };

// Today's CRM: a full height sidebar and content in a centered column, so those two are what "Default" selects.
const DEFAULT_THEME = { color: "default", chart: "default", font: "default", display: "default", scale: "none", radius: "", mode: "light", layout: "centered", collapsible: "icon", variant: "sidebar" };

// Dark is the kit's neutral dark on our token names. Zella Voice has no dark look yet, so this is a stand in.
const DARK = {
  bg: "oklch(0.145 0 0)", sidebar: "oklch(0.205 0 0)", card: "oklch(0.205 0 0)", subtle: "oklch(0.269 0 0)", alt: "oklch(0.235 0 0)",
  primary: "oklch(0.922 0 0)", "on-primary": "oklch(0.205 0 0)", "primary-hover": "oklch(0.85 0 0)", "primary-ring": "oklch(0.556 0 0)",
  "primary-soft": "color-mix(in oklab, var(--zella-live) 22%, transparent)", "nav-active": "color-mix(in oklab, var(--zella-live) 22%, transparent)", "nav-hover": "oklch(1 0 0 / 8%)",
  text: "oklch(0.985 0 0)", "text-2": "oklch(0.92 0 0)", "text-secondary": "oklch(0.708 0 0)", "text-faint": "oklch(0.708 0 0)",
  border: "oklch(1 0 0 / 12%)", "border-strong": "oklch(0.556 0 0)",
  ...Object.fromEntries(Object.entries({ success: "oklch(0.8 0.14 163)", info: "oklch(0.78 0.11 270)", warning: "oklch(0.83 0.14 80)", danger: "oklch(0.76 0.14 15)" })
    .flatMap(([k, c]) => [[k, c], [`${k}-bg`, `color-mix(in oklab, ${c} 16%, transparent)`], [`${k}-border`, `color-mix(in oklab, ${c} 40%, transparent)`]])),
};

function themeCss(t) {
  const v = {}, z = (o) => Object.entries(o).forEach(([k, x]) => { v[`--zella-${k}`] = x; });
  const dark = t.mode === "dark", color = COLORS.find(([k]) => k === t.color)?.[2][0];
  if (dark) { z(DARK); v["color-scheme"] = "dark"; }
  if (color) {
    z({ primary: color, "on-primary": "#fff", "primary-hover": `color-mix(in oklab, ${color} 90%, black)`, "primary-ring": color, "nav-active": `color-mix(in oklab, ${color} 15%, transparent)`, "nav-marker": color });
    v["--sidebar-accent-foreground"] = dark ? "#fff" : "#000";
  }
  (COLORS.find(([k]) => k === t.chart)?.[2] ?? ZELLA_CHART).forEach((c, i) => { v[`--chart-${i + 1}`] = c; });
  if (t.font !== "default") z({ font: familyOf(FONTS, t.font) });
  if (t.display !== "default") z({ display: familyOf(DISPLAY_FONTS, t.display) });
  else if (t.font !== "default") z({ display: familyOf(FONTS, t.font) });
  if (t.radius) {
    const r = RADIUS[t.radius], px = (n) => `${+(r * n).toFixed(1)}px`;
    z({ "radius-control": px(1), "radius-sm": px(1), "radius-md": px(1), "radius-note": px(0.8), "radius-nested": px(0.4), "radius-lg": px(1.4), "radius-panel": px(1.4), "radius-card": px(1.4) });
  }
  const s = SCALE[t.scale];
  if (s) {
    const px = (n) => `${+n.toFixed(2)}px`;
    z({ "text-lg": px(16 * s.lg), "text-md": px(15 * s.base), "text-base": px(14 * s.base), "text-sm": px(13 * s.sm) });
    v["--mock-space"] = px(4 * s.space);
  }
  return `html:root:root { ${Object.entries(v).map(([k, x]) => `${k}: ${x};`).join(" ")} }
${t.font === "overpass-mono" ? "body { letter-spacing: -0.05em; }" : ""}
${dark ? ".zv-brand-full { content: url(/brand/zella-voice-logo-sidebar-white.png); }" : ""}`;
}

// Our bridge writes the 4px spacing unit into each utility, so a variable cannot reach it. In the mock-up only, point
// those utilities at one variable the first time a scale is picked. A real build would make --spacing a token.
let spacingReady = false;
function readySpacing() {
  if (spacingReady) return;
  spacingReady = true;
  const visit = (rules) => { for (const r of rules) {
    if (r.style && r.selectorText?.includes("tw")) for (const p of [...r.style]) {
      const x = r.style.getPropertyValue(p);
      if (/calc\(-?[\d.]+px\)/.test(x)) r.style.setProperty(p, x.replace(/calc\((-?[\d.]+)px\)/g, (_, n) => `calc(var(--mock-space, 4px) * ${n / 4})`), r.style.getPropertyPriority(p));
    }
    if (r.cssRules) visit(r.cssRules);
  } };
  for (const s of document.styleSheets) { try { visit(s.cssRules); } catch { /* a font stylesheet from another host */ } }
}

const ThemeContext = createContext(null);
const useTheme = () => useContext(ThemeContext);

export function MockTheme({ children }) {
  const [theme, setTheme] = useState(DEFAULT_THEME);
  useEffect(() => { if (theme.scale !== "none") readySpacing(); }, [theme.scale]);
  const set = (patch) => setTheme((t) => ({ ...t, ...patch }));
  return <ThemeContext.Provider value={{ theme, set }}><style>{themeCss(theme)}</style>{children(theme)}</ThemeContext.Provider>;
}

export function ModeButton() {
  const { theme, set } = useTheme();
  const dark = theme.mode === "dark";
  return <Button variant="ghost" size="icon" aria-label={dark ? "Switch to light mode" : "Switch to dark mode"} onClick={() => set({ mode: dark ? "light" : "dark" })}><Icon name={dark ? "light_mode" : "dark_mode"} size="sm" /></Button>;
}

const Dots = ({ colors }) => <span aria-hidden="true" className="tw:flex tw:shrink-0 tw:gap-1">{colors.map((c, i) => <span key={i} className="tw:size-2 tw:rounded-full" style={{ backgroundColor: c }} />)}</span>;
const Row = ({ label, children, desktop }) => <div role="group" aria-label={label.replace(":", "")} className={`tw:flex-col tw:gap-3 ${desktop ? "tw:hidden tw:lg:flex" : "tw:flex"}`}><Label className="tw:leading-none">{label}</Label>{children}</div>;

// The kit's 32px controls with a mouse from 1024px; our 44px tap target below that
const SIZE = "tw:h-[var(--zella-tap-min)] tw:lg:pointer-fine:h-8";

function Pick({ label, value, onChange, options }) {
  return (
    <Row label={label}>
      <Select value={value} onValueChange={onChange}>
        <SelectTrigger aria-label={label.replace(":", "")} className={`tw:w-full tw:border-border tw:px-2.5 tw:data-[size=default]:h-[var(--zella-tap-min)] tw:lg:pointer-fine:data-[size=default]:h-8`}><SelectValue /></SelectTrigger>
        <SelectContent align="end" position="popper">
          {options.map(([v, name, dots, font]) => <SelectItem key={v} value={v} className="tw:min-h-[var(--zella-tap-min)] tw:lg:pointer-fine:min-h-0" style={font ? { fontFamily: font } : undefined}>{dots ? <Dots colors={dots} /> : null}{name}</SelectItem>)}
        </SelectContent>
      </Select>
    </Row>
  );
}

function Toggles({ label, value, onChange, options, desktop }) {
  return (
    <Row label={label} desktop={desktop}>
      <ToggleGroup.Root type="single" value={value} onValueChange={onChange} aria-label={label.replace(":", "")} className="tw:flex tw:w-full tw:gap-2">
        {options.map(([v, name]) => (
          <ToggleGroup.Item key={v} value={v} aria-label={name ?? "None"} className={`tw:flex tw:grow tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-2.5 tw:text-sm tw:font-medium tw:outline-none tw:hover:bg-muted tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:data-[state=on]:bg-muted ${SIZE}`}>
            {name ?? <Icon name="block" size="sm" />}
          </ToggleGroup.Item>
        ))}
      </ToggleGroup.Root>
    </Row>
  );
}

// Escape closes an open list first, not the panel under it
const keepForList = (e) => { if (document.querySelector("[data-slot=select-content]")) e.preventDefault(); };

export function ThemeCustomizer({ open }) {
  const { theme: t, set } = useTheme();
  const { state, setOpen } = useSidebar();
  const [shown, setShown] = useState(false);
  useEffect(() => { if (open) setShown(true); }, [open]); // not defaultOpen: the drawer then reads the first click as a swipe
  useEffect(() => { // the kit's fonts, so each name shows in its own font
    if (document.querySelector("link[data-mock-fonts]")) return;
    document.head.append(Object.assign(document.createElement("link"), { rel: "stylesheet", href: FONT_CSS }));
    document.head.lastElementChild.setAttribute("data-mock-fonts", "");
  }, []);
  const collapse = (v) => { if (!v) return; setOpen(v === "expanded"); if (v !== "expanded") set({ collapsible: v }); };
  const reset = () => { setOpen(true); set(DEFAULT_THEME); };
  const random = () => {
    const pick = (a) => a[Math.floor(Math.random() * a.length)];
    const c = Math.floor(Math.random() * COLORS.length), ch = (c + pick([-2, -1, 0, 0, 1, 2]) + COLORS.length) % COLORS.length;
    set({ color: COLORS[c][0], chart: COLORS[ch][0], font: pick(FONTS)[0], display: pick(DISPLAY_FONTS)[0], radius: pick(Object.keys(RADIUS)), scale: pick(["none", "sm", "lg"]), layout: pick(["full", "centered"]), variant: pick(["inset", "sidebar", "floating"]) });
    collapse(pick(["expanded", "icon", "offcanvas"]));
  };
  return (
    <Drawer direction="right" open={shown} onOpenChange={setShown}>
      <DrawerTrigger asChild><Button variant="ghost" size="icon" aria-label="Customize"><Icon name="palette" size="sm" /></Button></DrawerTrigger>
      <DrawerPortal>
        <DrawerPrimitive.Content data-slot="drawer-content" onEscapeKeyDown={keepForList} className="zv tw:group/drawer-content tw:fixed tw:inset-y-0 tw:right-0 tw:z-50 tw:flex tw:w-3/4 tw:flex-col tw:rounded-s-xl tw:border-l tw:border-border tw:bg-popover tw:text-popover-foreground tw:outline-none tw:sm:max-w-[384px]">
          <DrawerHeader className="tw:gap-0.5 tw:text-left">
            <DrawerTitle className="tw:text-lg tw:font-medium">Customize</DrawerTitle>
            <DrawerDescription>Adjust the look and feel of the dashboard.</DrawerDescription>
          </DrawerHeader>
          <div className="tw:grid tw:min-h-0 tw:gap-4 tw:overflow-y-auto tw:px-4 tw:pb-1">
            <Pick label="Theme color:" value={t.color} onChange={(color) => set({ color })} options={[["default", "Default", [t.mode === "dark" ? DARK.primary : "#0B0F1A"]], ...COLORS.map(([v, n, s]) => [v, n, [s[0]]])]} />
            <Pick label="Chart colors:" value={t.chart} onChange={(chart) => set({ chart })} options={[["default", "Default", ZELLA_CHART], ...COLORS]} />
            <Pick label="Font:" value={t.font} onChange={(font) => set({ font })} options={FONTS.map(([v, n]) => [v, n, null, familyOf(FONTS, v)])} />
            <Pick label="Display font:" value={t.display} onChange={(display) => set({ display })} options={DISPLAY_FONTS.map(([v, n]) => [v, n, null, familyOf(DISPLAY_FONTS, v)])} />
            <Toggles label="Scale:" value={t.scale} onChange={(v) => set({ scale: v || "none" })} options={[["none"], ["sm", "XS"], ["lg", "LG"]]} />
            <Toggles label="Radius:" value={t.radius} onChange={(radius) => set({ radius })} options={[["none"], ["sm", "SM"], ["md", "MD"], ["lg", "LG"], ["xl", "XL"]]} />
            <Toggles label="Color schema:" value={t.mode} onChange={(mode) => mode && set({ mode })} options={[["light", "Light"], ["dark", "Dark"]]} />
            <Toggles desktop label="Content layout" value={t.layout} onChange={(layout) => layout && set({ layout })} options={[["full", "Full"], ["centered", "Centered"]]} />
            <Toggles desktop label="Sidebar collapse:" value={state === "collapsed" ? t.collapsible : "expanded"} onChange={collapse} options={[["expanded", "Expanded"], ["icon", "Icon"], ["offcanvas", "Offcanvas"]]} />
            <Toggles desktop label="Sidebar variant:" value={t.variant} onChange={(variant) => variant && set({ variant })} options={[["inset", "Inset"], ["sidebar", "Sidebar"], ["floating", "Floating"]]} />
          </div>
          <DrawerFooter>
            <div className="tw:mt-4 tw:flex tw:gap-2">
              <Button variant="outline" className={`tw:flex-1 tw:bg-transparent tw:font-medium ${SIZE}`} onClick={random}><Icon name="shuffle" size="sm" />Random</Button>
              <Button className={`tw:flex-1 tw:font-medium ${SIZE}`} onClick={reset}>Reset to Default</Button>
            </div>
          </DrawerFooter>
        </DrawerPrimitive.Content>
      </DrawerPortal>
    </Drawer>
  );
}
