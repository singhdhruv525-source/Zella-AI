// The business page's sections, drawn once (ARC-7) in the kit's parts (owner-approved mock-ups
// web/src/dev/KitBusinessTabs*.jsx and KitBusinessSetupTabs.jsx): a section card with its title, line and one action, a
// facts list, the empty block, the "what is missing" strip before go live, a notice strip, a stat card, a timeline, a
// pager, tags, and the kit's Settings layout (a section menu on the left, the sections on the right). Colours only through
// the --zella-* tokens; every status has a word (UX-14); every control is at least 44px on a touch screen (UX-19).
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";

// a kit card's title as the section's heading
export const H2 = ({ children, id }) => <CardTitle><h2 id={id} className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;

// One section card. flush: the body runs edge to edge (a table, an empty block); otherwise it has the card's padding.
// id: the card's id (the Settings layout's menu scrolls to it and focuses it; a keyboard user sees the ring, UX-17).
export function Section({ id, title, description, action, flush = false, className, children }) {
  return (
    <Card id={id} tabIndex={id ? -1 : undefined} className={cn("tw:min-w-0 tw:scroll-mt-4 tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring", flush && "tw:gap-0 tw:py-0", className)}>
      <CardHeader className={cn(flush && "tw:py-4")}>
        <H2>{title}</H2>
        {description && <CardDescription>{description}</CardDescription>}
        {action && <CardAction className="tw:flex tw:flex-wrap tw:justify-end tw:gap-2">{action}</CardAction>}
      </CardHeader>
      {children !== undefined && children !== null && children !== false && (flush ? <div className="tw:min-w-0 tw:border-t">{children}</div> : <CardContent className="tw:min-w-0">{children}</CardContent>)}
    </Card>
  );
}

// A missing value is never blank (docs/WRITING.md): "Not set" in quiet text, or, before live, a warning badge that
// says the same word (the mock-up's "Not set").
export function Missing({ badge = false, children = "Not set" }) {
  return badge ? <StatusBadge tone="warning">{children}</StatusBadge> : <span className="tw:text-muted-foreground">{children}</span>;
}

// rows: [label, value, flag]; a value that is empty shows Missing. missingBadge: before live, a missing value whose row
// is flagged (true) is a badge, as the mock-up marks only the fields go live needs; the others say Not set quietly.
export function Facts({ rows, missingBadge = false }) {
  return (
    <dl className="tw:m-0 tw:grid tw:grid-cols-1 tw:gap-x-6 tw:gap-y-1 tw:text-sm tw:sm:grid-cols-[minmax(120px,auto)_minmax(0,1fr)] tw:sm:gap-y-3">
      {rows.map(([k, v, flag]) => (
        <div key={k} className="tw:contents">
          <dt className="tw:text-muted-foreground tw:max-sm:mt-2">{k}</dt>
          <dd className="tw:m-0 tw:min-w-0 tw:break-words">{v === null || v === undefined || v === "" ? <Missing badge={missingBadge && flag === true} /> : v}</dd>
        </div>
      ))}
    </dl>
  );
}

// Tags in one tone, each a word (UX-14)
export function Tags({ items, tone = "neutral" }) {
  return <div className="tw:flex tw:flex-wrap tw:gap-1.5">{items.map((t) => <StatusBadge key={t} tone={tone} className="tw:whitespace-normal">{t}</StatusBadge>)}</div>;
}

// What will appear here and how to get it (UX-11), with the one action that gets it, if any
export function EmptyBlock({ icon = "inbox", title, children, action }) {
  return (
    <div className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:px-6 tw:py-10 tw:text-center">
      <span className="tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-full tw:bg-[var(--zella-subtle)]" aria-hidden="true"><Icon name={icon} /></span>
      <strong className="tw:text-base tw:font-semibold tw:text-foreground">{title}</strong>
      {children && <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">{children}</p>}
      {action && <div className="tw:mt-2">{action}</div>}
    </div>
  );
}

// A state in place of a section's body: loading, error (with Try again) and stale each look different (UX-1)
export function BodyState({ state, title, detail, onRetry, retrying, rows = 3 }) {
  return <div className={cn(state === "loading" ? "tw:px-6 tw:pb-2" : "")}><StateView state={state} title={title} detail={detail} onRetry={onRetry} retrying={retrying} rows={rows} /></div>;
}

const STRIP = {
  warning: ["tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]", "tw:text-[var(--zella-warning)]"],
  danger: ["tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]", "tw:text-[var(--zella-danger)]"],
  success: ["tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)]", "tw:text-[var(--zella-success)]"],
  info: ["", "tw:text-muted-foreground"],
};

// A strip across the section: what happened or what is wrong, in words (role status, or alert for a problem)
export function Notice({ tone = "info", icon, title, children, action, alert = false, className }) {
  const [box, mark] = STRIP[tone] ?? STRIP.info;
  return (
    <Card role={alert ? "alert" : "status"} className={cn("tw:flex-row tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-4", box, className)}>
      <Icon name={icon ?? { warning: "pending_actions", danger: "error", success: "check_circle", info: "info" }[tone] ?? "info"} className={mark} />
      <div className="tw:min-w-0 tw:flex-[1_1_220px] tw:text-sm">
        {title && <span className="tw:font-semibold tw:text-foreground">{title} </span>}
        {children && <span className="tw:text-foreground">{children}</span>}
      </div>
      {action}
    </Card>
  );
}

// Before go live: what the section still needs, from the server's checks (sectionKit.js sectionTodo), and the one
// action that fixes it. A check that is done is said plainly; checks that weren't sent are never "done".
export function ToDo({ todo, action }) {
  if (!todo) return null;
  return <Notice tone={todo.open ? "warning" : "info"} icon={todo.open ? "pending_actions" : "schedule"} title={todo.title} action={action}>{todo.text}</Notice>;
}

// A number card: label, figure, a note, and anything under it (a progress bar)
export function StatCard({ label, value, note, tone, children, className }) {
  return (
    <Card className={cn("tw:min-w-0 tw:gap-2 tw:px-6", className)}>
      <span className="tw:text-sm tw:text-muted-foreground">{label}</span>
      <strong className={cn("tw:text-2xl tw:font-semibold tw:tabular-nums tw:break-words tw:text-foreground", tone === "danger" && "tw:text-[var(--zella-danger)]")}>{value}</strong>
      {note && <span className="tw:text-sm tw:text-muted-foreground">{note}</span>}
      {children}
    </Card>
  );
}

// A timeline: newest first. items: [{ key, title, meta, lines?, tone? }]
export function Timeline({ items }) {
  return (
    <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-5 tw:border-s tw:p-0 tw:ps-5">
      {items.map((it) => (
        <li key={it.key} className="tw:relative tw:min-w-0">
          <span className={cn("tw:absolute tw:-start-[25px] tw:top-1.5 tw:size-2.5 tw:rounded-full tw:border-2 tw:border-card",
            it.tone === "bad" ? "tw:bg-[var(--zella-danger)]" : it.tone === "good" ? "tw:bg-[var(--zella-success)]" : "tw:bg-[var(--zella-border-strong)]")} aria-hidden="true" />
          <div className="tw:font-medium tw:break-words tw:text-foreground">{it.title}</div>
          {it.meta && <div className="tw:text-sm tw:text-muted-foreground">{it.meta}</div>}
          {it.lines?.length > 0 && (
            <ul className="tw:m-0 tw:mt-2 tw:list-none tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-subtle)] tw:px-3 tw:py-2 tw:text-sm tw:break-words">
              {it.lines.map((l) => <li key={l}>{l}</li>)}
            </ul>
          )}
        </li>
      ))}
    </ol>
  );
}

// The table's footer: what is shown on the left, Previous and Next on the right (sectionKit.js pagerView)
export function Pager({ view, onPrev, onNext, busy = false }) {
  if (!view) return null;
  return (
    <nav aria-label="Pages" className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:px-6 tw:py-3 tw:text-sm tw:text-muted-foreground">
      <span>{view.text}</span>
      {view.paged && (
        <div className="tw:flex tw:gap-2">
          <Button type="button" variant="outline" size="icon" aria-label="Previous page" disabled={!view.prev || busy} onClick={onPrev}><Icon name="chevron_left" size="sm" /></Button>
          <Button type="button" variant="outline" size="icon" aria-label="Next page" disabled={!view.next || busy} onClick={onNext}><Icon name="chevron_right" size="sm" /></Button>
        </div>
      )}
    </nav>
  );
}

// The kit's Settings page: a section menu on the left (across the top on a narrow screen, scrolling inside itself) and
// the sections on the right. sections: [{ id, icon, label }]; each id is a Section's id. Choosing one scrolls to it and
// moves focus there (UX-17); motion only when the person allows it.
export function SettingsLayout({ sections, note, label = "Sections", children }) {
  const [current, setCurrent] = useState(sections[0]?.id ?? null);
  const go = (id) => {
    setCurrent(id);
    const el = typeof document !== "undefined" ? document.getElementById(id) : null;
    if (!el) return;
    const still = typeof window !== "undefined" && window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    el.scrollIntoView?.({ behavior: still ? "auto" : "smooth", block: "start" });
    el.focus?.({ preventScroll: true });
  };
  return (
    <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[200px_minmax(0,1fr)]">
      <nav aria-label={label} className="tw:min-w-0 tw:lg:sticky tw:lg:top-4 tw:lg:self-start">
        <ul className="tw:m-0 tw:flex tw:list-none tw:gap-1 tw:overflow-x-auto tw:p-0 tw:lg:flex-col">
          {sections.map((s) => (
            <li key={s.id} className="tw:shrink-0">
              <button type="button" onClick={() => go(s.id)} aria-current={current === s.id ? "true" : undefined}
                className={cn("tw:inline-flex tw:h-10 tw:w-full tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-start tw:text-sm tw:whitespace-nowrap tw:outline-none tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring",
                  current === s.id ? "tw:bg-[var(--zella-subtle)] tw:font-semibold tw:text-foreground" : "tw:text-muted-foreground tw:hover:text-foreground")}>
                <Icon name={s.icon} size="sm" />{s.label}
              </button>
            </li>
          ))}
        </ul>
        {note && <p className="tw:m-0 tw:mt-3 tw:hidden tw:px-3 tw:text-xs tw:text-muted-foreground tw:lg:block">{note}</p>}
      </nav>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">{children}</div>
    </div>
  );
}

// a list of rows inside a card, each a row of an icon square, words and an action (the mock-ups' Automations rows)
export function IconRow({ icon, title, badge, children, action }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-4 tw:first:pt-0 tw:last:pb-0">
      <span className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]" aria-hidden="true"><Icon name={icon} /></span>
      <div className="tw:min-w-0 tw:flex-[1_1_220px]">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span className="tw:font-medium tw:text-foreground">{title}</span>{badge}</div>
        {children && <div className="tw:text-sm tw:text-muted-foreground">{children}</div>}
      </div>
      {action}
    </div>
  );
}

// A row's "more" menu, the kit's dropdown (the header's Manage menu pattern, UX-15): items [{ key, label, detail, danger,
// disabled, run }], the destructive one last. No items: no button. text: a visible word on the button ("Manage") instead
// of the icon alone; label is still its accessible name.
export function RowMenu({ label, items, busy = false, text }) {
  if (!items?.length) return null;
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        {text
          ? <Button type="button" variant="outline" aria-label={label}>{text}<Icon name="expand_more" size="sm" /></Button>
          : <Button type="button" variant="ghost" size="icon" aria-label={label}><Icon name="more_horiz" size="sm" /></Button>}
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="tw:w-72 tw:max-w-[calc(100vw-32px)]">
        {items.map((it) => (
          <DropdownMenuItem key={it.key} variant={it.danger ? "destructive" : "default"} disabled={busy || it.disabled} onSelect={it.run}
            className="tw:flex-col tw:items-start tw:gap-0.5 tw:pointer-coarse:min-h-[var(--zella-tap-min)]">
            <span className="tw:font-medium">{it.label}</span>
            {it.detail && <span className="tw:text-xs tw:text-muted-foreground">{it.detail}</span>}
          </DropdownMenuItem>
        ))}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

// One check in a list, with its state in words for screen readers and an icon (UX-14). notNeeded: passed without the
// thing happening (neutral, never shown as done); pending: not done yet is grey "to do", never a red failure (go live
// checks, design review 1 Dec 2026); a failed check that isn't pending stays red.
const CHECK = {
  ok: ["check_circle", "tw:text-[var(--zella-success)]", "Done"],
  later: ["more_horiz", "tw:text-muted-foreground", "Not yet, can wait"],
  notNeeded: ["remove", "tw:text-muted-foreground", "Not needed"],
  todo: ["radio_button_unchecked", "tw:text-muted-foreground", "To do"],
  missing: ["error", "tw:text-[var(--zella-danger)]", "Needed"],
};
export function CheckRow({ ok, later, notNeeded, pending, title, detail }) {
  const kind = notNeeded ? "notNeeded" : ok ? "ok" : later ? "later" : pending ? "todo" : "missing";
  const [icon, tone, word] = CHECK[kind];
  return (
    <li className="tw:flex tw:items-start tw:gap-2" data-kind={kind}>
      <Icon name={icon} size="sm" className={cn("tw:mt-0.5 tw:shrink-0", tone)} />
      <span className="tw:min-w-0 tw:text-sm">
        <span className="tw:block tw:font-medium tw:text-foreground"><span className="tw:sr-only">{word}: </span>{title}</span>
        {detail && <span className="tw:block tw:break-words tw:text-muted-foreground">{detail}</span>}
      </span>
    </li>
  );
}

// "Details": a fold for what a section keeps but doesn't lead with (diagnostics, admin settings, full lists), closed
// until opened (owner-approved density, compare/differences.md 13 Dec 2026). The summary is a 44px target (UX-19).
// lazy: draw the contents only once opened, so cards inside that read the server don't on a plain visit
export function Details({ title = "Details", note, children, defaultOpen = false, lazy = false }) {
  const [seen, setSeen] = useState(defaultOpen);
  return (
    <Card className="tw:min-w-0 tw:gap-0 tw:py-0">
      <details className="tw:group" open={defaultOpen || undefined} onToggle={(e) => { if (e.currentTarget.open) setSeen(true); }}>
        <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:list-none tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:px-6 tw:py-3 tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&::-webkit-details-marker]:hidden">
          <span className="tw:min-w-0"><span className="tw:block tw:text-sm tw:font-semibold tw:text-foreground">{title}</span>{note && <span className="tw:block tw:text-sm tw:text-muted-foreground">{note}</span>}</span>
          <Icon name="expand_more" size="sm" className="tw:shrink-0 tw:motion-safe:transition-transform tw:group-open:rotate-180" />
        </summary>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4 tw:border-t tw:p-4 tw:sm:p-6">{lazy && !seen ? null : children}</div>
      </details>
    </Card>
  );
}
