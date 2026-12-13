import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";
import { StateView } from "./StateView.jsx";
import { nextSort, pageCount, pageWindow } from "./paging.js";
import { rowsState } from "./states.js";

const ARIA_SORT = { asc: "ascending", desc: "descending" };

// One table pattern (UX-15). Loading, error, denied and empty never look like each other (UX-1): until state is
// "ready" or "stale" the rows are replaced by StateView. Paged on the server (SCL-1, UX-23); scrolls inside itself
// on small screens (UX-21).
// columns: [{ key, label, sortable?, align?: "start"|"end", render?(row) }]
// state: "loading" | "ready" | "stale" | "error" | "denied", or the app's own "ok" / "failed" (rowsState).
// page is 1-based; onPage(n) gets the page to show. sort is { column, dir } and onSort gets the next one (or null):
// a page whose list reads zero-based pages or { key } sorts converts at its own edge.
export function DataTable({
  columns, rows = [], state = "ready", total = 0, page = 1, pageSize = 25, onPage, sort = null, onSort,
  rowActions, empty = {}, onRetry, label,
}) {
  state = rowsState(state);
  const showRows = state === "ready" || state === "stale";
  const count = pageCount(total, pageSize);
  const first = total === 0 ? 0 : Math.min((page - 1) * pageSize + 1, total);
  const last = Math.min(page * pageSize, total);

  return (
    <section aria-label={label} className="zv tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:shadow-[var(--zella-shadow-md)]">
      {state === "stale" ? <StateView state="stale" onRetry={onRetry} /> : null}
      {!showRows ? (
        <StateView state={state} onRetry={onRetry} />
      ) : rows.length === 0 ? (
        <StateView state="empty" title={empty.title} detail={empty.detail} />
      ) : (
        <Table>
          <TableHeader className="tw:bg-[var(--zella-alt)]">
            <TableRow>
              {columns.map((c) => {
                const active = sort?.column === c.key ? sort.dir : null;
                return (
                  <TableHead
                    key={c.key}
                    scope="col"
                    aria-sort={c.sortable ? (ARIA_SORT[active] ?? "none") : undefined}
                    className={cn("tw:h-12 tw:px-4 tw:text-sm tw:font-semibold tw:text-muted-foreground", c.align === "end" && "tw:text-right")}
                  >
                    {c.sortable && onSort ? (
                      <button
                        type="button"
                        onClick={() => onSort(nextSort(sort, c.key))}
                        className="tw:inline-flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-1 tw:rounded-sm tw:bg-transparent tw:px-0 tw:font-semibold tw:text-inherit tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-[var(--ring)]"
                      >
                        {c.label}
                        <Icon name={active === "asc" ? "arrow_upward" : active === "desc" ? "arrow_downward" : "unfold_more"} size="sm" />
                      </button>
                    ) : c.label}
                  </TableHead>
                );
              })}
              {rowActions ? <TableHead className="tw:w-px"><span className="tw:sr-only">Actions</span></TableHead> : null}
            </TableRow>
          </TableHeader>
          <TableBody>
            {rows.map((row, i) => (
              <TableRow key={row.id ?? i}>
                {columns.map((c) => (
                  <TableCell key={c.key} className={cn("tw:px-4 tw:py-3 tw:text-base", c.align === "end" && "tw:text-right tw:tabular-nums")}>
                    {c.render ? c.render(row) : row[c.key]}
                  </TableCell>
                ))}
                {rowActions ? <TableCell className="tw:text-right">{rowActions(row)}</TableCell> : null}
              </TableRow>
            ))}
          </TableBody>
        </Table>
      )}
      {showRows && count > 1 ? (
        <nav aria-label="Pages" className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:px-4 tw:py-2">
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Showing {first} to {last} of {total}</p>
          <div className="tw:flex tw:items-center tw:gap-1">
            <Button variant="ghost" size="icon" disabled={page <= 1} onClick={() => onPage?.(page - 1)} aria-label="Previous page">
              <Icon name="chevron_left" size="sm" />
            </Button>
            {pageWindow(page, count).map((n) => (
              <Button key={n} variant={n === page ? "secondary" : "ghost"} size="icon" aria-current={n === page ? "page" : undefined} onClick={() => onPage?.(n)}>
                {n}
              </Button>
            ))}
            <Button variant="ghost" size="icon" disabled={page >= count} onClick={() => onPage?.(page + 1)} aria-label="Next page">
              <Icon name="chevron_right" size="sm" />
            </Button>
          </div>
        </nav>
      ) : null}
    </section>
  );
}
