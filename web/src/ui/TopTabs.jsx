// The top tabs shell (owner decision MA6, the approved top tabs mock-up): wherever an admin page had a second sidebar,
// a header band in the context's tint (back link, mark, eyebrow, name, status chips, actions and a Manage menu on the
// right) and one pinned row of grouped pill tabs, or the setup stepper, above content at the full width. Only the
// layout: each page passes its own content, actions and server calls unchanged (NN-6). One shell for every such page
// (ARC-7, UX-15); the rules are in ui/topTabsLogic.js, the styles in ui/topTabs.css.
//
// Sticky: the header and the tabs pin to the top; past 48 px of scroll the header compacts to one line and returns under
// 8 px. Compact or on a phone, the actions marked fold move into Manage. Keyboard (WAI-ARIA tabs): one tab stop; Left,
// Right, Home and End move and open (automatic activation), wrapping across the groups; Up and Down stay with the page;
// Escape closes Manage only. Reduce motion turns the transitions off.
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import "./topTabs.css";
import { Icon } from "../BusinessUI";
import ManageMenu from "../business/ManageMenu";
import { useMedia } from "../admin/spaces/media.js";
import { PHONE_QUERY } from "../navigation/phoneTabs.js";
import { compactNext, reserveFor, fadeEdges, flatTabs, foldActions, rowScrollTarget, stepName, tabMove, tabName } from "./topTabsLogic.js";

const TINTS = ["biz", "core", "nova", "apex", "cust", "calm", "ind"];

// Whether the page has scrolled the header compact (window scroll; the admin page scrolls the window). While compact the
// header keeps the height it gave up as space below it (--zt-reserve), so the content never moves: the page's height and
// scroll position stay what the person made them, and only their scrolling changes the state (no flicker, no loop).
function useCompact(ref) {
  const [compact, setCompact] = useState(false);
  const state = useRef({ compact: false, full: 0 });
  useEffect(() => {
    const el = ref.current;
    if (!el) return undefined;
    let frame = 0;
    const reserve = () => {
      const h = state.current;
      if (!h.compact) h.full = el.offsetHeight;
      el.style.setProperty("--zt-reserve", `${reserveFor(h.compact ? h.full : 0, el.offsetHeight)}px`);
    };
    const check = () => {
      frame = 0;
      const doc = document.documentElement;
      const next = compactNext(state.current.compact, window.scrollY, { spare: doc.scrollHeight - window.innerHeight });
      if (next === state.current.compact) return;
      state.current.compact = next;
      setCompact(next);
    };
    const onScroll = () => { if (!frame) frame = requestAnimationFrame(check); };
    const ro = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(reserve);
    ro?.observe(el);
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll, { passive: true });
    reserve();
    check();
    return () => { ro?.disconnect(); window.removeEventListener("scroll", onScroll); window.removeEventListener("resize", onScroll); if (frame) cancelAnimationFrame(frame); };
  }, [ref]);
  // the reserve follows the class in the same frame, before the browser lays out the shorter header
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const h = state.current;
    if (!compact) { el.style.setProperty("--zt-reserve", "0px"); return; }
    el.style.setProperty("--zt-reserve", `${reserveFor(h.full, el.offsetHeight)}px`);
  }, [compact, ref]);
  return compact;
}

// The header's height as --zt-h on the page, so a column below can stay in view under it (the setup preview); and the
// phone's own sticky top bar as --zt-top, so the header pins under it
function useHeaderHeight(ref) {
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el || typeof ResizeObserver === "undefined") return undefined;
    const root = document.documentElement;
    const set = () => {
      const top = document.querySelector(".pn-top")?.getBoundingClientRect().height ?? 0;
      root.style.setProperty("--zt-top", `${Math.round(top)}px`);
      root.style.setProperty("--zt-h", `${Math.round(el.getBoundingClientRect().height + top)}px`);
    };
    const ro = new ResizeObserver(set);
    ro.observe(el);
    const bar = document.querySelector(".pn-top");
    if (bar) ro.observe(bar);
    set();
    return () => { ro.disconnect(); root.style.removeProperty("--zt-h"); root.style.removeProperty("--zt-top"); };
  }, [ref]);
}

// A sideways row (tabs or steps): the fade on the edge that has more, and the current item scrolled into the row only
// (never the page). selector: the current item; key: what changes it. The current item is brought back into the row
// when it changes and when the row's width changes (a resize, a phone turned); scrolling the row by hand never moves it.
function useRow(selector, key) {
  const row = useRef(null);
  const [fade, setFade] = useState({ start: false, end: false });
  const want = useRef(selector);
  useEffect(() => { want.current = selector; }, [selector]);
  const reveal = useCallback(() => {
    const el = row.current;
    const cur = el?.querySelector(want.current);
    if (!el || !cur) return;
    const a = el.getBoundingClientRect(), b = cur.getBoundingClientRect();
    const to = rowScrollTarget({ left: b.left - a.left + el.scrollLeft, width: b.width }, el);
    if (to === null) return;
    const still = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    if (typeof el.scrollTo === "function") el.scrollTo({ left: to, behavior: still ? "auto" : "smooth" }); else el.scrollLeft = to;
  }, []);
  useEffect(() => {
    const el = row.current;
    if (!el) return undefined;
    const upd = () => setFade((f) => {
      const n = fadeEdges(el.scrollLeft, el.clientWidth, el.scrollWidth);
      return n.start === f.start && n.end === f.end ? f : n;
    });
    let width = el.clientWidth;
    const resized = () => { upd(); if (el.clientWidth !== width) { width = el.clientWidth; reveal(); } };
    el.addEventListener("scroll", upd, { passive: true });
    const ro = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(resized);
    ro?.observe(el);
    upd();
    return () => { el.removeEventListener("scroll", upd); ro?.disconnect(); };
  }, [reveal]);
  useEffect(() => { reveal(); }, [selector, key, reveal]);
  return [row, fade];
}

const fadeClass = (fade) => `${fade.start ? " has-start" : ""}${fade.end ? " has-end" : ""}`;

// One row of grouped pill tabs (role tablist). groups: [{ key, label, tabs: [{ key, label, hint, quiet }] }]; current:
// the open tab's key; onSelect(key): open it. idPrefix names each tab `${idPrefix}-tab-${key}`; controls(key) the panel
// it controls (default `${idPrefix}-panel`; null when the page has no single panel). Also used alone, without the band,
// where a page already had top tabs (adminOps Tabs, Security and abuse).
export function PillTabs({ label, groups, current, onSelect, idPrefix, controls, className = "" }) {
  const flat = flatTabs(groups);
  const refs = useRef([]);
  const [row, fade] = useRow('[aria-selected="true"]', current);
  const many = groups.length > 1;
  return (
    <div className={`zt-row${fadeClass(fade)} ${className}`.trim()}>
      <div ref={row} className="zt-tabs" role="tablist" aria-label={label} aria-orientation="horizontal">
        {groups.map((g) => (
          <div key={g.key} className="zt-group" role="none">
            {many && g.label && <span className="zt-group-name" aria-hidden="true">{g.label}</span>}
            <div className="zt-group-tabs" role="none">
              {g.tabs.map((t) => {
                const i = flat.findIndex((x) => x.key === t.key);
                const on = current === t.key;
                return (
                  <button key={t.key} ref={(el) => { refs.current[i] = el; }} id={`${idPrefix}-tab-${t.key}`} type="button" role="tab"
                    aria-selected={on} aria-controls={controls === null ? undefined : controls ? controls(t.key) : `${idPrefix}-panel`} aria-label={tabName(t.label, t.hint)}
                    tabIndex={on ? 0 : -1} className="zt-tab" onClick={() => onSelect(t.key)}
                    onKeyDown={(event) => {
                      const next = tabMove(event.key, i, flat.length);
                      if (next === null) return;
                      event.preventDefault();
                      onSelect(flat[next].key, { keyboard: true });
                      refs.current[next]?.focus();
                    }}>
                    <span className="zt-pill">{t.label}{t.hint && <em className={`zt-badge${t.quiet ? " is-quiet" : ""}${t.tone === "danger" ? " is-danger" : ""}`}>{t.hint}</em>}</span>
                  </button>
                );
              })}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

// The same pills as links to addresses (a view per address: AI and phone, the Settings pages). items: [{ key, label,
// href, badge, badgeLabel }]; onGo(key) for a plain click. The current one has aria-current="page".
export function PillNav({ label, items, current, onGo, className = "" }) {
  const [row, fade] = useRow('[aria-current="page"]', current);
  return (
    <nav className={`zt-row${fadeClass(fade)} ${className}`.trim()} aria-label={label}>
      <div ref={row} className="zt-tabs">
        {items.map((it) => (
          <a key={it.key} href={it.href} className="zt-tab" aria-current={current === it.key ? "page" : undefined}
            onClick={(e) => { if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return; e.preventDefault(); onGo(it.key); }}>
            <span className="zt-pill">{it.label}{it.badge ? <em className="zt-badge is-count" aria-label={it.badgeLabel}>{it.badge}</em> : null}</span>
          </a>
        ))}
      </div>
    </nav>
  );
}

// The setup stepper: a nav named Setup steps with an ordered list of buttons, each with its saved state in words
// (Done, Optional, Not yet, Needs attention: only the server's saved state counts) and aria-current="step" on the open one.
// groups: [{ key, label, items: [{ key, index, label, state, word, current, disabled, ariaLabel }] }]; count: all steps.
function Stepper({ label, groups, count, done, onPick, disabled }) {
  const [row, fade] = useRow('[aria-current="step"]', groups.flatMap((g) => g.items).find((s) => s.current)?.key);
  return (
    <nav className={`zt-steps-wrap zt-row${fadeClass(fade)}`} aria-label={label}>
      <div ref={row} className="zt-steps">
        {groups.map((g) => (
          <div key={g.key} className={`zt-sg${g.items.length && g.items.every((s) => s.state === "done") ? " is-done" : ""}`}>
            <span className="zt-group-name" aria-hidden="true">{g.label}</span>
            <ol>
              {g.items.map((s) => (
                <li key={s.key}>
                  <button type="button" className={`zt-step is-${s.state}`} aria-current={s.current ? "step" : undefined}
                    aria-label={stepName(s.index, count, s.ariaLabel)} disabled={disabled || s.disabled} onClick={() => onPick(s)}>
                    <span className="zt-dot" aria-hidden="true">
                      {s.state === "done" ? <Icon name="check" size="sm" /> : s.state === "failed" ? <Icon name="priority_high" size="sm" /> : <b>{s.index + 1}</b>}
                    </span>
                    <span className="zt-step-name" aria-hidden="true">{s.label}</span>
                    <span className="zt-step-word" aria-hidden="true">{s.word}</span>
                  </button>
                </li>
              ))}
            </ol>
          </div>
        ))}
      </div>
      <div className="zt-progress" aria-hidden="true"><i style={{ width: `${Math.round((done / Math.max(count, 1)) * 100)}%` }} /></div>
    </nav>
  );
}

// The shell. tint: biz, core, nova, apex, cust, calm, or ind with tintStyle { "--zt-t", "--zt-k", "--zt-d" } (an
// industry's identity colours). back: { label, onClick }. chips: nodes, the first stays when compact. actions:
// [{ key, node, fold: "compact" | "phone", menu: { label, detail, run } }]. menu: { items, id, label, disabled, text } for
// Manage (text: the button's word, Manage unless given). tabs: PillTabs props; steps: Stepper props; below: a second row (the Settings pages). label names the
// header region.
export default function TopTabs({
  tint = "calm", tintStyle, back, mark, eyebrow, title, titleTag: Title = "h1", titleRef, line, chips = [], actions = [], menu,
  tabs, steps, below, label, className = "",
}) {
  const ref = useRef(null);
  const compact = useCompact(ref);
  const phone = useMedia(PHONE_QUERY);
  useHeaderHeight(ref);
  const folded = foldActions(actions, { compact, phone });
  const menuItems = [...folded.menu, ...(menu?.items ?? [])];
  const shownChips = chips.filter(Boolean);
  return (
    <div ref={ref} className={`zt${compact ? " is-compact" : ""} ${className}`.trim()} data-compact={compact ? "true" : "false"}>
      <section className={`zt-band zt-t-${TINTS.includes(tint) ? tint : "calm"}`} style={tintStyle} aria-label={label}>
        <span className="zt-deco" aria-hidden="true" />
        {back && (
          <button type="button" className="zt-back" onClick={back.onClick} aria-label={`Back to ${back.label}`}>
            <Icon name="arrow_back" size="sm" /><span className="zt-back-label">{back.label}</span>
          </button>
        )}
        <div className="zt-id">
          {mark && <span className="zt-mark" aria-hidden="true">{mark}</span>}
          <div className="zt-txt">
            {eyebrow && <span className="zt-eyebrow">{eyebrow}</span>}
            <Title className="zt-title" tabIndex={titleRef ? -1 : undefined} ref={titleRef}>{title}</Title>
            {line && <span className="zt-line">{line}</span>}
            {shownChips.length > 0 && (
              <span className="zt-chips">{shownChips.map((c, i) => <span key={i} className="zt-chip">{c}</span>)}</span>
            )}
          </div>
        </div>
        {(folded.shown.length > 0 || menuItems.length > 0) && (
          <div className="zt-acts">
            {actions.filter((a) => folded.shown.includes(a.key)).map((a) => <span key={a.key} className="zt-act">{a.node}</span>)}
            {menuItems.length > 0 && <ManageMenu items={menuItems} disabled={menu?.disabled} id={menu?.id} label={menu?.label} text={menu?.text} />}
          </div>
        )}
      </section>
      {tabs && <PillTabs {...tabs} />}
      {steps && <Stepper {...steps} />}
      {below}
    </div>
  );
}
