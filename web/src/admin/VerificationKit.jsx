// The Verification page's parts, as the shadcn UI Kit's Orders page (owner approved mock-up, 13 Dec 2026:
// /dev/mockups/verification-kit): the card of four numbers, the list card's tabs, search, Filters and Refresh, the
// documents table and the line under it. Shared by the desk (admin/VerificationDesk.jsx, documents_page) and the older
// screen (VerificationQueue.jsx, documents_queue), so both look the same whichever server answers (ARC-7). Only layout:
// every read, write and rule stays in the page that uses these parts.
import { useRef } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";
import { Select } from "./adminOps";
import { isCount } from "./loadStatus";
import { tabKeyTarget } from "../business/tabs.js";
import { formatDate } from "../ownerFormat.js";
import { DOCUMENT_TABS, KIND_OPTIONS, docAge, fileLine, kindLabel, stageWord, statusBadge, waitedWords } from "./verification.js";

// One card, four numbers (two by two on a phone). A count that couldn't be read says so in words, never 0 (UX-1); while
// the first answer is on its way each number is a skeleton.
export function VerificationStats({ cells, loading }) {
  return (
    <Card data-section="stats" className="zv tw:gap-0 tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
      <dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:md:grid-cols-4">
        {cells.map((c, i) => (
          <div key={c.key} data-stat={c.key}
            className={cn("tw:flex tw:min-w-0 tw:flex-col tw:gap-1 tw:px-5 tw:py-4", i && "tw:border-s", i === 2 && "tw:max-md:border-s-0 tw:max-md:border-t", i === 3 && "tw:max-md:border-t")}>
            <dt className="tw:text-sm tw:text-muted-foreground">{c.label}</dt>
            <dd className="tw:m-0 tw:flex tw:min-h-8 tw:items-center tw:text-2xl tw:font-semibold tw:tabular-nums">
              {loading ? <Skeleton className="tw:h-7 tw:w-12" aria-hidden="true" />
                : c.value === null ? <span data-stat-missing className="tw:text-sm tw:font-normal tw:text-muted-foreground">Not available</span>
                : c.value.toLocaleString("en-US")}
            </dd>
            {loading ? <dd className="tw:m-0"><Skeleton className="tw:h-4 tw:w-28" aria-hidden="true" /></dd>
              : c.note ? <dd className="tw:m-0 tw:text-xs tw:text-muted-foreground">{c.note}</dd> : null}
          </div>
        ))}
      </dl>
      {loading && <span className="tw:sr-only" role="status">Loading the counts</span>}
    </Card>
  );
}

// The segmented tabs, each with its count when the server gave a real one (no count is better than a made-up 0).
// Roving focus: one tab in the Tab order; Left, Right, Home and End move between them (WAI-ARIA tabs).
export function DocumentTabs({ status, totals, onPick, idBase, label = "Documents" }) {
  const refs = useRef([]);
  const tabs = DOCUMENT_TABS;
  const panelId = `${idBase}-panel`;
  return (
    <div className="tw:max-w-full tw:overflow-x-auto">
      <div role="tablist" aria-label={label} aria-orientation="horizontal" className="tw:inline-flex tw:w-max tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-1">
        {tabs.map(([key, name], i) => {
          const on = key === status;
          return (
            <button key={key} ref={(el) => { refs.current[i] = el; }} type="button" role="tab" id={`${idBase}-tab-${key}`}
              aria-selected={on} aria-controls={panelId} tabIndex={on ? 0 : -1}
              onClick={() => onPick(key)}
              onKeyDown={(e) => {
                const next = tabKeyTarget(e.key, i, tabs.length, "horizontal");
                if (next === null) return;
                e.preventDefault();
                onPick(tabs[next][0]);
                refs.current[next]?.focus();
              }}
              className={cn(
                "tw:inline-flex tw:h-8 tw:items-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm tw:whitespace-nowrap tw:outline-none tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring",
                on ? "tw:bg-card tw:font-semibold tw:text-foreground tw:shadow-sm" : "tw:text-muted-foreground tw:hover:text-foreground",
              )}>
              {name}{" "}
              {isCount(totals?.[key]) && <span data-tab-count className="tw:text-xs tw:tabular-nums">{totals[key].toLocaleString("en-US")}</span>}
            </button>
          );
        })}
      </div>
    </div>
  );
}

// The row above the table: the tabs, then search, Filters (document kind) and Refresh. Neither read searches on the
// server, so the search box says what it searches (searchLabel) and Filters says it filters what is loaded.
export function ListToolbar({ tabs, query, onQuery, searchLabel, kind, onKind, filterHint, onRefresh, loading }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:px-4 tw:py-3">
      {tabs}
      <div className="tw:ms-auto tw:flex tw:min-w-0 tw:flex-[1_1_240px] tw:justify-end tw:gap-2">
        <div className="tw:relative tw:min-w-0 tw:flex-1 tw:sm:max-w-64">
          <Icon name="search" size="sm" className="tw:pointer-events-none tw:absolute tw:top-1/2 tw:left-3 tw:-translate-y-1/2 tw:text-muted-foreground" />
          <Input type="search" aria-label={searchLabel} placeholder={searchLabel} className="tw:ps-9" value={query} onChange={(e) => onQuery(e.target.value)} />
        </div>
        <Popover>
          <PopoverTrigger asChild>
            <Button type="button" variant="outline" data-filter="kind">
              <Icon name="filter_list" size="sm" /> Filters{kind ? " (1)" : ""}
            </Button>
          </PopoverTrigger>
          <PopoverContent align="end" className="zv tw:grid tw:w-72 tw:max-w-[calc(100vw-32px)] tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:shadow-[var(--zella-shadow-pop)]">
            <Select label="Document kind" value={kind} onChange={(v) => onKind(v ?? "")} any="All kinds" options={KIND_OPTIONS} />
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{filterHint}</p>
            {kind && <Button type="button" variant="ghost" onClick={() => onKind("")}>Clear filters</Button>}
          </PopoverContent>
        </Popover>
        <Button type="button" variant="outline" size="icon" onClick={onRefresh} disabled={loading} aria-label={loading ? "Loading" : "Refresh"} title="Refresh">
          <Icon name="refresh" size="sm" />
        </Button>
      </div>
    </div>
  );
}

// The documents: Business (with its stage), Document (kind, file name and size), Uploaded (date and how long it has
// waited, or when it was decided), Status, and the row's action. Never the file itself or a link (PRV-3). On a phone
// the upload date folds under the business, and on All the status too (the other tabs are one status each), so
// nothing scrolls sideways (UX-21). The server's order is shown on Uploaded: waiting oldest first, the rest newest first.
// renderAction(doc): the row's buttons. onOpenBusiness: the business name opens it (the older screen). showNote: a
// rejected document's reason under its status (the older screen, which has no document pop-up to show it).
export function DocumentsTable({ rows, status, renderAction, onOpenBusiness, showNote = false, actionClass = "tw:w-[112px]" }) {
  const fold = status === "all";
  const sort = status === "pending_review" ? "ascending" : "descending";
  return (
    <Table className="tw:table-fixed tw:text-base">
      <TableHeader className="tw:[&_th]:h-11 tw:[&_th]:text-sm tw:[&_th]:font-medium tw:[&_th]:text-muted-foreground">
        <TableRow className="tw:hover:bg-transparent">
          <TableHead className="tw:ps-5">Business</TableHead>
          <TableHead>Document</TableHead>
          <TableHead aria-sort={sort} className="tw:hidden tw:w-[150px] tw:md:table-cell">
            Uploaded <Icon name={sort === "ascending" ? "arrow_upward" : "arrow_downward"} size="sm" className="tw:align-middle" />
          </TableHead>
          <TableHead className="tw:hidden tw:w-[180px] tw:sm:table-cell">Status</TableHead>
          <TableHead className={cn(actionClass, "tw:pe-3")}><span className="tw:sr-only">Actions</span></TableHead>
        </TableRow>
      </TableHeader>
      <TableBody>
        {rows.map((d) => {
          const [tone, word] = statusBadge(d.status);
          const stage = stageWord(d.business_status) || "Stage not known";
          const decided = d.reviewed_at ? `Decided ${formatDate(d.reviewed_at)}` : "";
          return (
            <TableRow key={d.id} data-doc={d.id}>
              <TableCell className="tw:py-3 tw:ps-5 tw:align-top tw:whitespace-normal">
                <div className="tw:font-medium tw:[overflow-wrap:anywhere]">
                  {onOpenBusiness ? (
                    <button type="button" className="tw:rounded-[var(--zella-radius-control)] tw:text-left tw:font-medium tw:underline-offset-4 tw:outline-none tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:pointer-coarse:min-h-[var(--zella-tap-min)]"
                      onClick={() => onOpenBusiness(d.business_id)}>{d.business_name}</button>
                  ) : d.business_name}
                </div>
                <div className="tw:text-sm tw:text-muted-foreground">{stage}<span className="tw:md:hidden">, uploaded {formatDate(d.created_at)}</span></div>
                {fold && <div className="tw:mt-1 tw:sm:hidden"><StatusBadge tone={tone}>{word}</StatusBadge></div>}
                {/* the status column is hidden on a phone: the reason the owner sees stays in the row (CodeAnt on #807) */}
                {showNote && d.status === "rejected" && d.review_note && <div className="tw:mt-1 tw:text-sm tw:text-muted-foreground tw:[overflow-wrap:anywhere] tw:sm:hidden">{d.review_note}</div>}
              </TableCell>
              <TableCell className="tw:py-3 tw:align-top tw:whitespace-normal">
                <div className="tw:flex tw:items-start tw:gap-2">
                  <Icon name={d.kind === "owner_identity" ? "badge" : "description"} size="sm" className="tw:mt-0.5 tw:shrink-0 tw:text-muted-foreground" />
                  <div className="tw:min-w-0">
                    <div className="tw:[overflow-wrap:anywhere]">{kindLabel(d.kind)}</div>
                    <div className="tw:text-sm tw:text-muted-foreground tw:[overflow-wrap:anywhere]">{fileLine(d) || "No file name"}</div>
                  </div>
                </div>
              </TableCell>
              <TableCell className="tw:hidden tw:py-3 tw:align-top tw:whitespace-normal tw:md:table-cell">
                <div>{formatDate(d.created_at)}</div>
                <div className="tw:text-sm tw:text-muted-foreground">{d.status === "pending_review" ? waitedWords(docAge(d)) : decided}</div>
              </TableCell>
              <TableCell className="tw:hidden tw:py-3 tw:align-top tw:whitespace-normal tw:sm:table-cell">
                <StatusBadge tone={tone}>{word}</StatusBadge>
                {showNote && d.status === "rejected" && d.review_note && <div className="tw:mt-1 tw:text-sm tw:text-muted-foreground tw:[overflow-wrap:anywhere]">{d.review_note}</div>}
              </TableCell>
              <TableCell className="tw:py-3 tw:pe-3 tw:text-end tw:align-top tw:whitespace-normal">{renderAction(d)}</TableCell>
            </TableRow>
          );
        })}
      </TableBody>
    </Table>
  );
}

// What the list area says instead of rows when there are none to show: an empty tab, a search with no match, a list
// that isn't switched on. Loading and a failed load use StateView, so none of these can look like them (UX-1).
export function ListMessage({ icon, title, detail, action }) {
  return (
    <div role="status" className="zv tw:flex tw:flex-col tw:items-center tw:gap-2 tw:px-5 tw:py-10 tw:text-center">
      <span className="tw:grid tw:size-12 tw:place-items-center tw:rounded-full tw:bg-muted tw:text-muted-foreground"><Icon name={icon} /></span>
      <strong className="tw:text-lg tw:font-semibold">{title}</strong>
      {detail && <p className="tw:m-0 tw:max-w-prose tw:text-muted-foreground">{detail}</p>}
      {action}
    </div>
  );
}

// The line under the table ("3 waiting, oldest first"), with the pager when there is more than one page.
export function ListFooter({ text, children }) {
  return (
    <div data-list-footer className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:px-5 tw:py-3">
      <span className="tw:text-sm tw:text-muted-foreground tw:tabular-nums">{text}</span>
      {children}
    </div>
  );
}

// Previous and Next (0 based page). Off while a page loads, so one click never asks twice (UX-4).
export function Pager({ page, total, size, disabled, onPage }) {
  return (
    <div className="tw:flex tw:items-center tw:gap-1">
      <Button type="button" variant="outline" size="icon" disabled={disabled || page === 0} onClick={() => onPage(page - 1)} aria-label="Previous page">
        <Icon name="chevron_left" size="sm" />
      </Button>
      <Button type="button" variant="outline" size="icon" disabled={disabled || (page + 1) * size >= total} onClick={() => onPage(page + 1)} aria-label="Next page">
        <Icon name="chevron_right" size="sm" />
      </Button>
    </div>
  );
}
