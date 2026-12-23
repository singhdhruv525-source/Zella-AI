// The All, Missed and Transcripts tabs: one list, filtered, searched and paged by the server over the whole call history
// (sql/zella_calls_search_page.sql; before it is applied, zella_calls_page without search and days). It carries no transcripts
// or recording links, and never shows a phone number.
import { useCallback, useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuLabel, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { PAGE_SIZE, loadPeople, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { useServerPages, useSettled } from "../crm/paging";
import { filterOf, filtersOn, listArgs, missingFunction } from "./callsHub";
import { OUTCOMES, callerName, lengthWords, recordingAllowed, resultWords, whatHappened, whenWords } from "./callWords";
import { PageRow, PersonAvatar } from "./parts";

// what else is known about a call, on one small line
function details(call, tab, nameOf) {
  const followUp = (call.follow_ups ?? []).some((f) => !f.done);
  const work = [call.direction === "outbound" && "Outgoing call", call.outcome && OUTCOMES[call.outcome], call.assigned_to && `With ${nameOf[call.assigned_to] ?? "a team member"}`, followUp && "Follow up set"].filter(Boolean);
  const kept = [recordingAllowed(call) && "Recording", tab !== "transcripts" && call.has_transcript && "Transcript"].filter(Boolean);
  return { short: work.join(", "), full: [...work, ...kept].join(", ") };   // a phone has no room for what the call itself shows
}

export function CallList({ workspace, tab, range, basic, onBasic, refreshKey, receptionist, roster, onOpen, hrefOf }) {
  const tz = workspace.timezone;
  const [text, setText] = useState("");
  const [filters, setFilters] = useState({});   // each tab keeps its own
  const search = useSettled(text);
  const filter = filterOf(tab, filters[tab] ?? "all");
  const setFilter = (value) => setFilters((f) => ({ ...f, [tab]: value }));
  const onError = useCallback((error) => { if (basic || !missingFunction(error)) return false; onBasic(); return true; }, [basic, onBasic]);
  const list = useServerPages(basic ? "zella_calls_page" : "zella_calls_search_page", listArgs({ businessId: workspace.id, tab, filter, search, range, tz, basic }), PAGE_SIZE, { onError });
  const { reload, rows } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  const ids = [...new Set(rows.map((c) => c.customer_id).filter(Boolean))].sort();
  const people = useLoad(() => loadPeople(ids), [ids.join(",")]);
  const narrowed = Boolean(search.trim() || range || (tab !== "missed" && filter !== "all"));

  return (
    <>
      {(!basic || tab !== "missed") && (
        <div className="tw:flex tw:flex-wrap tw:gap-2 tw:px-4 tw:pb-4">
          {!basic && (
            <InputGroup className="tw:max-sm:flex-1 tw:sm:w-80">
              <InputGroupInput type="search" value={text} onChange={(e) => setText(e.target.value)} enterKeyHint="search" aria-label="Search calls" placeholder={tab === "transcripts" ? "Search name or what was said" : "Search name or what they asked"} />
              <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
            </InputGroup>
          )}
          {tab !== "missed" && (
            <DropdownMenu modal={false}>
              <DropdownMenuTrigger asChild><Button variant="outline"><Icon name="filter_list" size="sm" />Filters{filter !== "all" && <Badge variant="secondary">1<span className="tw:sr-only"> on</span></Badge>}</Button></DropdownMenuTrigger>
              <DropdownMenuContent align="start" className="zv">
                <DropdownMenuLabel>Show</DropdownMenuLabel>
                <DropdownMenuRadioGroup value={filter} onValueChange={setFilter}>
                  {filtersOn(tab).map(([key, label]) => <DropdownMenuRadioItem key={key} value={key} className="tw:min-h-[var(--zella-tap-min)]">{label}</DropdownMenuRadioItem>)}
                </DropdownMenuRadioGroup>
              </DropdownMenuContent>
            </DropdownMenu>
          )}
        </div>
      )}
      {list.status === "stale" && <div className="tw:px-4 tw:pb-4"><Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={reload}>Try again</Button>}>{list.error}</Notice></div>}
      {people.error && <div className="tw:px-4 tw:pb-4"><Notice tone="warning" icon="person" role="alert" title="The callers' names didn't load" action={<Button variant="outline" onClick={people.reload}>Try again</Button>}>The calls below are right; their names are missing.</Notice></div>}
      <div className="tw:border-t tw:border-border" aria-busy={list.loading}>
        {!list.data && list.status !== "failed" ? <div className="tw:px-4"><StateView state="loading" rows={5} /></div>
          : list.status === "failed" ? <StateView state="error" title="The calls didn't load" detail={list.error} onRetry={reload} retrying={list.loading} />
            : !rows.length ? (
              <div className="tw:flex tw:flex-col tw:items-center tw:pb-8">
                {narrowed ? <StateView state="empty" title="No calls match" detail="Try other words, other days or another filter." />
                  : <StateView state="empty" title={tab === "missed" ? "No missed calls" : tab === "transcripts" ? "No transcripts yet" : "No calls yet"}
                    detail={tab === "missed" ? "Calls nobody answered show here until someone follows up." : tab === "transcripts" ? `What callers said and how ${receptionist} answered shows here after a call.` : `When someone calls your Zella Voice number, ${receptionist} answers and the call shows here with what they asked.`} />}
                {(text || filter !== "all") && tab !== "missed" && <Button variant="outline" onClick={() => { setText(""); setFilter("all"); }}>Clear search and filters</Button>}
              </div>
            ) : (
              <>
                <Table>
                  <TableHeader><TableRow>
                    <TableHead className="tw:ps-4">Caller</TableHead>
                    <TableHead className="tw:hidden tw:md:table-cell">What happened</TableHead>
                    <TableHead className="tw:hidden tw:lg:table-cell">When</TableHead>
                    <TableHead className="tw:hidden tw:lg:table-cell">Length</TableHead>
                    <TableHead className="tw:pe-4 tw:text-right">Result</TableHead>
                  </TableRow></TableHeader>
                  <TableBody>
                    {rows.map((c) => {
                      const name = callerName(personName(people.data?.[c.customer_id]));
                      const result = resultWords(c, receptionist), more = details(c, tab, roster.nameOf), when = whenWords(c.created_at, tz);
                      return (
                        // the whole row opens the call: the link in the first cell covers it; the space under it brings the whole row into view
                        <TableRow key={c.id} className="tw:relative tw:[&>td]:py-2 tw:[&>td]:whitespace-normal">
                          <TableCell className="tw:ps-4">
                            <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3">
                              <PersonAvatar name={name} />
                              <span className="tw:min-w-0">
                                <a href={hrefOf(c.id)} data-call={c.id} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button > 0) return; e.preventDefault(); onOpen(c.id); }}
                                  aria-label={`${name}, ${when}. Open the call`}
                                  className="tw:block tw:scroll-mb-40 tw:font-medium tw:text-foreground tw:no-underline tw:outline-none tw:after:absolute tw:after:inset-0 tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring tw:focus-visible:after:ring-inset">{name}</a>
                                <span className="tw:line-clamp-2 tw:text-sm tw:text-muted-foreground tw:md:hidden">{whatHappened(c)}</span>
                                <span className="tw:block tw:text-xs tw:text-muted-foreground tw:lg:hidden">{when}</span>
                                {more.short && <span className="tw:block tw:text-xs tw:text-muted-foreground tw:md:hidden">{more.short}</span>}
                              </span>
                            </div>
                          </TableCell>
                          <TableCell className="tw:hidden tw:max-w-md tw:md:table-cell">
                            <span className={`tw:line-clamp-2 ${c.summary ? "" : "tw:text-muted-foreground"}`}>{whatHappened(c)}</span>
                            {more.full && <span className="tw:block tw:text-xs tw:text-muted-foreground">{more.full}</span>}
                          </TableCell>
                          <TableCell className="tw:hidden tw:whitespace-nowrap! tw:text-muted-foreground tw:lg:table-cell">{when}</TableCell>
                          <TableCell className="tw:hidden tw:whitespace-nowrap! tw:tabular-nums tw:text-muted-foreground tw:lg:table-cell">{lengthWords(c.duration_seconds)}</TableCell>
                          <TableCell className="tw:pe-4 tw:text-right"><StatusBadge tone={result.tone}>{result.label}</StatusBadge></TableCell>
                        </TableRow>
                      );
                    })}
                  </TableBody>
                </Table>
                <PageRow page={list.shownPage} total={list.total} shown={rows.length} size={PAGE_SIZE} hasNext={list.hasNext} busy={list.loading} onPrev={list.prev} onNext={list.next} noun="call" />
              </>
            )}
      </div>
    </>
  );
}
