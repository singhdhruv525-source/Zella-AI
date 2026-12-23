// Customize (owner approved 22 Dec 2026): the UI Kit's own panel, word for word and in its order, for the CRM. Each choice
// applies at once, for the person signed in only, and is saved with their other appearance settings (appearance.js). The
// names come from crmLook.js and every value from styles/tokens.css.
import { ToggleGroup } from "radix-ui";
import { Drawer as DrawerPrimitive } from "vaul";
import { Button } from "@/components/ui/button";
import { Drawer, DrawerDescription, DrawerFooter, DrawerHeader, DrawerPortal, DrawerTitle, DrawerTrigger } from "@/components/ui/drawer";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Icon } from "@/Icon";
import { lookOf, sidebarMode, updateAppearance, updateLook, useAppearance, useAppearanceSave } from "@/appearance";
import { CHART_COLORS, COLORS, DARK_READY, DEFAULT_LOOK, DISPLAY_FONTS, FONTS, RADII } from "@/crmLook";

// Light or dark, one tap in the header. Not drawn until every page reads well in dark (DARK_READY).
export function ModeButton() {
  const dark = lookOf(useAppearance()).mode === "dark";
  if (!DARK_READY) return null;
  return <Button variant="ghost" size="icon" aria-label={dark ? "Switch to light mode" : "Switch to dark mode"} onClick={() => updateLook({ mode: dark ? "light" : "dark" })}><Icon name={dark ? "light_mode" : "dark_mode"} size="sm" /></Button>;
}

const shade = (color, n) => `var(${`--zella-palette-${color}-${n}`})`;
const themeDots = (color) => [color === "default" ? "var(--zella-ink)" : shade(color, 600)];
const chartDots = (color) => (color === "default" ? ["var(--zella-ink)", "var(--zella-text-secondary)", "var(--zella-border-strong)", "var(--zella-border)", "var(--zella-subtle)"] : [600, 500, 400, 300, 200].map((n) => shade(color, n)));
const Dots = ({ colors }) => <span aria-hidden="true" className="tw:flex tw:shrink-0 tw:gap-1">{colors.map((c, i) => <span key={i} className="tw:size-2 tw:rounded-full" style={{ backgroundColor: c }} />)}</span>;
const plain = (label) => label.replace(":", "");
const Row = ({ label, children, desktop }) => <div role="group" aria-label={plain(label)} className={`tw:flex-col tw:gap-3 ${desktop ? "tw:hidden tw:lg:flex" : "tw:flex"}`}><Label className="tw:leading-none">{label}</Label>{children}</div>;

// The kit's 32px controls with a mouse from 1024px; our 44px tap target below that
const SIZE = "tw:h-[var(--zella-tap-min)] tw:lg:pointer-fine:h-8";

function Pick({ label, value, onChange, options, dots }) {
  return (
    <Row label={label}>
      <Select value={value} onValueChange={onChange}>
        <SelectTrigger aria-label={plain(label)} className="tw:w-full tw:border-border tw:px-2.5 tw:data-[size=default]:h-[var(--zella-tap-min)] tw:lg:pointer-fine:data-[size=default]:h-8"><SelectValue /></SelectTrigger>
        <SelectContent align="end" position="popper">
          {options.map(([v, name]) => <SelectItem key={v} value={v} className="tw:min-h-[var(--zella-tap-min)] tw:lg:pointer-fine:min-h-0">{dots ? <Dots colors={dots(v)} /> : null}{name}</SelectItem>)}
        </SelectContent>
      </Select>
    </Row>
  );
}

function Toggles({ label, value, onChange, options, desktop }) {
  return (
    <Row label={label} desktop={desktop}>
      <ToggleGroup.Root type="single" value={value} onValueChange={onChange} aria-label={plain(label)} className="tw:flex tw:w-full tw:gap-2">
        {options.map(([v, name]) => (
          <ToggleGroup.Item key={v} value={v} aria-label={name ?? "None"} className={`tw:flex tw:grow tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-2.5 tw:text-sm tw:font-medium tw:outline-none tw:hover:bg-muted tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:data-[state=on]:bg-muted ${SIZE}`}>
            {name ?? <Icon name="block" size="sm" />}
          </ToggleGroup.Item>
        ))}
      </ToggleGroup.Root>
    </Row>
  );
}

const pick = (list) => list[Math.floor(Math.random() * list.length)];
function randomLook() {
  const colors = COLORS.slice(1), c = Math.floor(Math.random() * colors.length);
  return {
    color: colors[c][0], chart: colors[(c + pick([-2, -1, 0, 0, 1, 2]) + colors.length) % colors.length][0], font: pick(FONTS)[0], display: pick(DISPLAY_FONTS)[0],
    radius: pick(RADII), scale: pick(["none", "sm", "lg"]), layout: pick(["full", "centered"]), variant: pick(["inset", "sidebar", "floating"]), collapse: pick(["icon", "offcanvas"]),
  };
}

// A choice only this device has is said here too, not only at the top of the page
function SaveLine() {
  const save = useAppearanceSave();
  return <p role="status" className="tw:text-xs tw:text-muted-foreground">{save.status === "failed" ? "Shown on this device, but not saved to your account yet. Try again from the message on the page." : save.status === "saved" ? "Only you see this look." : "Saving…"}</p>;
}

// Escape closes an open list first, not the panel under it
const keepForList = (e) => { if (document.querySelector("[data-slot=select-content]")) e.preventDefault(); };

export function CustomizePanel() {
  const appearance = useAppearance();
  const look = lookOf(appearance);
  const folded = sidebarMode(appearance) === "compact";
  const collapse = (v) => { if (v) updateAppearance({ sidebar: v === "expanded" ? "full" : "compact", look: { ...look, ...(v === "expanded" ? {} : { collapse: v }) } }); };
  const set = (key) => (value) => { if (value) updateLook({ [key]: value }); };
  return (
    <Drawer direction="right">
      <DrawerTrigger asChild><Button variant="ghost" size="icon" aria-label="Customize"><Icon name="palette" size="sm" /></Button></DrawerTrigger>
      <DrawerPortal>
        <DrawerPrimitive.Content data-slot="drawer-content" onEscapeKeyDown={keepForList} className="zv tw:group/drawer-content tw:fixed tw:inset-y-0 tw:right-0 tw:z-[60] tw:flex tw:w-3/4 tw:flex-col tw:rounded-s-xl tw:border-l tw:border-border tw:bg-popover tw:text-popover-foreground tw:outline-none tw:sm:max-w-[384px]">
          <DrawerHeader className="tw:gap-0.5 tw:text-left">
            <DrawerTitle className="tw:text-lg tw:font-medium">Customize</DrawerTitle>
            <DrawerDescription>Adjust the look and feel of the dashboard.</DrawerDescription>
          </DrawerHeader>
          <div className="tw:grid tw:min-h-0 tw:gap-4 tw:overflow-y-auto tw:px-4 tw:pb-1">
            <Pick label="Theme color:" value={look.color} onChange={set("color")} options={COLORS} dots={themeDots} />
            <Pick label="Chart colors:" value={look.chart} onChange={set("chart")} options={CHART_COLORS} dots={chartDots} />
            <Pick label="Font:" value={look.font} onChange={set("font")} options={FONTS} />
            <Pick label="Display font:" value={look.display} onChange={set("display")} options={DISPLAY_FONTS} />
            <Toggles label="Scale:" value={look.scale} onChange={(v) => updateLook({ scale: v || "none" })} options={[["none"], ["sm", "XS"], ["lg", "LG"]]} />
            <Toggles label="Radius:" value={look.radius} onChange={(radius) => updateLook({ radius })} options={[["none"], ["sm", "SM"], ["md", "MD"], ["lg", "LG"], ["xl", "XL"]]} />
            {DARK_READY ? <Toggles label="Color schema:" value={look.mode} onChange={set("mode")} options={[["light", "Light"], ["dark", "Dark"]]} /> : null}
            <Toggles desktop label="Content layout" value={look.layout} onChange={set("layout")} options={[["full", "Full"], ["centered", "Centered"]]} />
            <Toggles desktop label="Sidebar collapse:" value={folded ? look.collapse : "expanded"} onChange={collapse} options={[["expanded", "Expanded"], ["icon", "Icon"], ["offcanvas", "Offcanvas"]]} />
            <Toggles desktop label="Sidebar variant:" value={look.variant} onChange={set("variant")} options={[["inset", "Inset"], ["sidebar", "Sidebar"], ["floating", "Floating"]]} />
          </div>
          <DrawerFooter>
            <SaveLine />
            <div className="tw:flex tw:gap-2">
              <Button variant="outline" className={`tw:flex-1 tw:bg-transparent tw:font-medium ${SIZE}`} onClick={() => updateLook(randomLook())}><Icon name="shuffle" size="sm" />Random</Button>
              <Button className={`tw:flex-1 tw:font-medium ${SIZE}`} onClick={() => updateAppearance({ sidebar: "full", look: DEFAULT_LOOK })}>Reset to Default</Button>
            </div>
          </DrawerFooter>
        </DrawerPrimitive.Content>
      </DrawerPortal>
    </Drawer>
  );
}
