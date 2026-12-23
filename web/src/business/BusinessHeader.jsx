// One business's page header, the kit's User Profile card (owner-approved mock-up web/src/dev/KitBusinessProfile.jsx):
// a quiet cover band, the industry's icon in a circle over it, the business's name with its honest status, one line
// about it, its facts, Edit setup and a "more" menu, and the row of section tabs along the card's bottom edge.
// What it says comes from business/header.js (headerView, tabRow); the page keeps every action and its confirm dialog.
//
// Tabs (WAI-ARIA tabs): one tab stop, Left, Right, Home and End move and open (tabKeyTarget, horizontal: Up and Down
// stay with the page), each tab controls its panel (bd-tab-<slug>, bd-panel-<slug>). A tab's hint is in its name
// ("People, No owner") and shows as a dot. On a narrow screen the row scrolls sideways inside the card.
import { Fragment, useRef } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";
import { tabKeyTarget } from "./tabs.js";
import { fadeClass, useRow } from "../ui/TopTabs.jsx";

const DOT = {
  warning: "tw:bg-[var(--zella-warning)]",
  danger: "tw:bg-[var(--zella-danger)]",
  quiet: "tw:bg-[var(--zella-border-strong)]",
};

// view: headerView(data); icon: the industry's Material Symbol; tabs: tabRow(...); current: the open tab's slug.
// onEdit: Edit setup; menu: [{ key, label, detail, danger, disabled, run }] (Refresh, then the Manage items); busy turns
// the menu's actions off while one is saving. A signup opened from Businesses, Signups uses the same header (D-348):
// backLabel names where Back goes, actions are its own buttons (Approve, Ask for changes, Decline; Send finish link),
// ariaLabel names its row of tabs.
export default function BusinessHeader({ name, view, icon, onBack, onEdit, menu, busy, tabs, current, onSelect, backLabel = "Businesses", actions = null, ariaLabel = "Business sections" }) {
  const refs = useRef([]);
  // the shared row (ui/TopTabs.jsx): the open tab is brought into the row when it changes and when the row's width
  // changes (a phone turned), never moving the page; fade marks the edge that has more tabs
  const [row, fade] = useRow('[aria-selected="true"]', current);
  const edit = view.edit;
  return (
    <>
      <div>
        <Button type="button" variant="ghost" size="sm" className="tw:-ms-2 tw:text-muted-foreground" onClick={onBack}>
          <Icon name="arrow_back" size="sm" />{backLabel}
        </Button>
      </div>
      <Card className="tw:gap-0 tw:overflow-clip tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
        <div className="tw:h-24 tw:bg-[var(--zella-subtle)] tw:md:h-32" aria-hidden="true" />
        <div className="tw:relative tw:px-5 tw:pb-4 tw:md:px-6">
          <div className="tw:-mt-12 tw:flex tw:size-24 tw:items-center tw:justify-center tw:rounded-full tw:border-4 tw:border-card tw:bg-[var(--zella-subtle)] tw:text-foreground" aria-hidden="true">
            <Icon name={icon} className="tw:text-[40px]!" />
          </div>
          <div className="tw:mt-3 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
            <div className="tw:min-w-0 tw:flex-[1_1_280px]">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em] tw:break-words tw:text-foreground">{name}</h1>
                {view.badges.map((x) => <StatusBadge key={x.label} tone={x.tone}>{x.label}</StatusBadge>)}
              </div>
              <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">{view.line}</p>
              {view.meta.length > 0 && (
                <ul className="tw:m-0 tw:mt-2 tw:flex tw:list-none tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:p-0 tw:text-sm tw:text-muted-foreground" aria-label="About this business">
                  {view.meta.map((m) => (
                    <li key={m.key} className="tw:inline-flex tw:items-center tw:gap-1.5"><Icon name={m.icon} size="sm" />{m.text}</li>
                  ))}
                </ul>
              )}
            </div>
            {/* a signup's several buttons may wrap on a phone; a business's two never need to */}
            <div className={cn("tw:flex tw:flex-wrap tw:gap-2", actions ? "tw:min-w-0" : "tw:shrink-0")}>
              {actions}
              {/* before live, finishing setup is the page's one main action; once live it steps back (UX-7) */}
              {edit && (
                <Button type="button" variant={edit.primary ? "default" : "outline"} disabled={edit.disabled} title={edit.title} onClick={onEdit}>
                  <Icon name="edit" size="sm" />{edit.label}
                </Button>
              )}
              <DropdownMenu>
                <DropdownMenuTrigger asChild>
                  <Button type="button" variant="outline" size="icon" aria-label="More actions"><Icon name="more_horiz" size="sm" /></Button>
                </DropdownMenuTrigger>
                <DropdownMenuContent align="end" className="tw:w-72 tw:max-w-[calc(100vw-32px)]">
                  {menu.map((it, i) => (
                    <Fragment key={it.key}>
                      {i === 1 && <DropdownMenuSeparator />}
                      <DropdownMenuItem variant={it.danger ? "destructive" : "default"} disabled={busy || it.disabled} onSelect={it.run}
                        className="tw:flex-col tw:items-start tw:gap-0.5 tw:pointer-coarse:min-h-[var(--zella-tap-min)]">
                        <span className="tw:font-medium">{it.label}</span>
                        {it.detail && <span className="tw:text-xs tw:text-muted-foreground">{it.detail}</span>}
                      </DropdownMenuItem>
                    </Fragment>
                  ))}
                </DropdownMenuContent>
              </DropdownMenu>
            </div>
          </div>
        </div>
        <div className={`bd-tabrow${fadeClass(fade)}`}>
          <div ref={row} className="tw:overflow-x-auto tw:px-3 tw:md:px-4">
          <div role="tablist" aria-label={ariaLabel} aria-orientation="horizontal" className="tw:flex tw:w-max tw:gap-1">
            {tabs.map((t, i) => {
              const on = t.slug === current;
              return (
                <Fragment key={t.slug}>
                {/* a thin line between the groups (Run it, Set up, Money); decoration only */}
                {t.divider && <span aria-hidden="true" className="tw:my-3 tw:w-px tw:shrink-0 tw:self-stretch tw:bg-border" />}
                <button ref={(el) => { refs.current[i] = el; }} type="button" role="tab" id={`bd-tab-${t.slug}`}
                  aria-selected={on} aria-controls={`bd-panel-${t.slug}`} aria-label={t.name} tabIndex={on ? 0 : -1}
                  onClick={() => onSelect(t.slug)}
                  onKeyDown={(event) => {
                    const next = tabKeyTarget(event.key, i, tabs.length, "horizontal");
                    if (next === null) return;
                    event.preventDefault();
                    // focus moves only when the tab changed: a person who chose to stay keeps it here (CodeAnt on #899)
                    if (onSelect(tabs[next].slug) !== false) refs.current[next]?.focus();
                  }}
                  className={cn(
                    "tw:-mb-px tw:inline-flex tw:h-12 tw:items-center tw:gap-1.5 tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap tw:outline-none tw:focus-visible:rounded-[var(--zella-radius-control)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset",
                    on ? "tw:border-foreground tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground tw:hover:text-foreground",
                  )}>
                  {t.label}
                  {/* the count as a plain small number after the label, as the owner-approved mock-up; its words are in the
                      tab's name */}
                  {t.count !== undefined && <span aria-hidden="true" className="tw:text-xs tw:font-normal tw:tabular-nums tw:text-muted-foreground">{t.count}</span>}
                  {t.dot && <span className={cn("tw:size-1.5 tw:shrink-0 tw:rounded-full", DOT[t.dot])} aria-hidden="true" />}
                </button>
                </Fragment>
              );
            })}
          </div>
          </div>
        </div>
      </Card>
    </>
  );
}
