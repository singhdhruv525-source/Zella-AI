import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { actionLabel, formatDateTime } from "./ownerFormat";
import { friendlyError } from "./admin/adminOps";
import catalog from "../supabase/functions/_shared/catalog.json";
import { RECORD_TYPES, auditActionOptions, auditQuery, entryWho, filtersOn, isSystemRecord, recordTypeLabel } from "./adminAccess";
import { changeRows } from "./business/changes";
import { formatInstant, viewerZone } from "./lib/time";
import { Empty, Facts, Field, Heading, LoadError, Notice, TAP } from "./admin/secaudit/parts.jsx";
import { TICKET_WORDS_NEED_SUPPORT, exportLeftOutText, ticketWordsHidden } from "./copy/ticketWords.js";

// Admin > Audit logs, in the owner's UI Kit (owner approved mock-up, 20 Dec 2026; web/src/dev/KitSecurityAudit.jsx).
// Every admin and system change: filters (business, action, person, record type in words, days in the viewer's zone),
// "Show system changes" (the database's automatic records, hidden by default; the export follows the same switch),
// CSV export (ACC-12), and each entry in a side panel: who, when, what changed, the raw record one click away.
// On a phone the filters fold behind a Filters button that says how many are on.

const ACTIONS = auditActionOptions(catalog);
const label = (action) => catalog.audit_actions[action] ?? actionLabel(action);
const SYSTEM = "Zella Voice system";
// The full moment: "Nov 16, 2026 at 2:49 PM", in the viewer's zone, labelled (AA23).
function fullDateTime(value) {
  if (!value) return "";
  return formatInstant(value, viewerZone(), { label: true });
}

// Plain relative time: "5 days ago", "Yesterday", never "5 d ago".
function relative(value) {
  if (!value) return "";
  const minutes = Math.round((Date.now() - new Date(value).getTime()) / 60000);
  if (minutes < 1) return "Just now";
  if (minutes < 60) return minutes === 1 ? "1 minute ago" : `${minutes} minutes ago`;
  const hours = Math.round(minutes / 60);
  if (hours < 24) return hours === 1 ? "1 hour ago" : `${hours} hours ago`;
  const days = Math.round(hours / 24);
  if (days === 1) return "Yesterday";
  if (days < 30) return `${days} days ago`;
  return "";
}

// What an opened entry changed, as a readable list (owner approved 25 Nov 2026); the raw record is one click away.
// "not set" reads as the empty value; a stored moment reads "Nov 16, 2026 at 2:49 PM" (the raw record keeps the stored
// value) (only a whole, valid timestamp is reformatted; anything else, such as month 13, keeps its own text)
const STAMP = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?$/;
// a stored word such as "not_launched" reads "Not launched" (the raw record keeps the stored word)
const WORD = /^[a-z]+(_[a-z]+)+$/;
const words = (v) => { const t = v.replace(/_/g, " "); return t.charAt(0).toUpperCase() + t.slice(1); };
const cap = (v) => (v === "not set" ? <Empty /> : STAMP.test(v) && !Number.isNaN(new Date(v).getTime()) ? fullDateTime(v) : WORD.test(v) ? words(v) : v);
function ChangeList({ log }) {
  if (isSystemRecord(log.action)) {
    const fields = Array.isArray(log.new_data?.changed_fields) ? log.new_data.changed_fields : [];
    return (
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">
        A system record names what changed but doesn&apos;t keep the values before and after.{fields.length ? ` Fields: ${fields.map((f) => String(f).replace(/_/g, " ")).join(", ")}.` : ""}
      </p>
    );
  }
  const rows = changeRows(log.old_data, log.new_data);
  if (!rows.length) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No field changed in this entry.</p>;
  const both = Boolean(log.old_data && log.new_data);
  return (
    <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-2" aria-label={both ? "What changed" : "What was recorded"}>
      {rows.map((r) => (
        <div key={r.key} className="tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">
          <dt className="tw:text-muted-foreground">{r.label}</dt>
          <dd className="tw:m-0 tw:mt-1 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:break-words">
            {both && r.hadBefore && <><span>{cap(r.before)}</span><Icon name="arrow_forward" size="sm" /></>}
            <span className="tw:font-medium">{cap(log.new_data ? r.after : r.before)}</span>
          </dd>
        </div>
      ))}
    </dl>
  );
}

const NONE = { businessId: "", auditAction: "", actorId: "", from: "", to: "", entityType: "", entityId: "", system: false };
// The From and To days are days in this browser's time zone, the zone the times on the page are shown in; the server
// filters and exports with the same day bounds.
// The zone is read at each use, so a change of the computer's zone while the page is open is followed everywhere.
const zone = () => viewerZone();   // the person's own zone (their profile's, else the device's), AA23
const withZone = (q) => (q.from || q.to ? { ...q, timeZone: zone() } : q);
const zoneWords = () => zone().replace(/_/g, " ");

export default function AuditLogs({ onOpenBusiness }) {
  const [logs, setLogs] = useState([]);
  const [businesses, setBusinesses] = useState([]);
  const [people, setPeople] = useState([]);
  const [filters, setFilters] = useState(NONE);
  const [canExport, setCanExport] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [notice, setNotice] = useState("");
  const [exportError, setExportError] = useState("");
  const set = (key) => (e) => setFilters((f) => ({ ...f, [key]: e.target.value }));
  // the cursor and the rows on screen belong to the filters that produced them (listKey)
  const [cursor, setCursor] = useState(null);
  const [listKey, setListKey] = useState(null);
  const [listOk, setListOk] = useState(false);   // the last first page read for these filters succeeded
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [open, setOpen] = useState(null);
  const [filtersOpen, setFiltersOpen] = useState(false);

  const key = JSON.stringify([auditQuery(filters), zone()]);
  const request = useRef(0);
  const load = useCallback(async (before) => {
    const id = ++request.current;
    const forKey = key;   // these filters and this zone (rebuilt when either changes)
    setLoading(true);
    setError("");
    try {
      const data = await callOwnerFunction("audit_logs", { ...withZone(auditQuery(filters)), before });
      if (id !== request.current) return;
      if (!data || !Array.isArray(data.logs)) throw new Error("The audit log couldn't be read. Try again.");
      setLogs((current) => (before ? [...current, ...data.logs] : data.logs));
      setCursor(data.nextCursor ?? null);
      setListKey(forKey);
      if (!before) setListOk(true);
      if (data.businesses) setBusinesses(data.businesses);
      if (data.people) setPeople(data.people);
      if (!before) setCanExport(Boolean(data.canExport));
    } catch (err) {
      if (id !== request.current) return;
      setError(friendlyError(err));
      if (!before) setListOk(false);   // the rows on screen stay, marked as from before this failed refresh
      if (err?.status === 403) setCanExport(false);   // no access now: no Export either, until a first page says so
    } finally {
      if (id === request.current) setLoading(false);
    }
  }, [filters, key]);   // key holds the zone: its day bounds are rebuilt when the profile's zone loads or changes

  useEffect(() => {
    load(null);
    return () => { request.current += 1; };
  }, [load]);

  // ACC-12: the filtered log as a CSV file, at most 10,000 entries; the export itself is audited. It follows the same
  // filters, the system changes switch included, and says so.
  async function exportCsv() {
    setExporting(true);
    setExportError("");
    setNotice("");
    try {
      const r = await callOwnerFunction("audit_export", withZone(auditQuery(filters)));
      const url = URL.createObjectURL(new Blob([r.csv], { type: "text/csv;charset=utf-8" }));
      const a = Object.assign(document.createElement("a"), { href: url, download: r.filename });
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
      const which = filters.system ? "System changes are included." : "System changes are left out, as on the page.";
      // the file leaves out what a support ticket says for an admin without Support access, and the notice says in how many entries
      const leftOut = exportLeftOutText(r.ticketWordsHiddenRows);
      setNotice(`${r.truncated ? `Exported the newest ${r.rows.toLocaleString()} entries. Narrow the filters to export the rest.` : `Exported ${r.rows.toLocaleString()} entries.`} ${which}${leftOut ? ` ${leftOut} ${TICKET_WORDS_NEED_SUPPORT}` : ""}`);
    } catch (err) {
      setExportError(friendlyError(err));
    } finally {
      setExporting(false);
    }
  }
  // the rows on screen were read with other filters (a new list is loading or failed): no paging from them
  const stale = listKey !== null && (listKey !== key || !listOk);
  const chosen = filtersOn({ ...filters, system: false });   // the filters narrowing the list (the switch widens it)
  const forRecord = (log) => { setOpen(null); setFilters({ ...NONE, system: filters.system || isSystemRecord(log.action), entityType: log.entity_type ?? "", entityId: log.entity_id ?? "" }); };
  const openLog = open ? logs.find((l) => l.id === open) : null;

  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <Heading title="Audit logs" text="Every admin and system change: who did it, what changed and when. Nobody can edit or remove an entry."
        actions={<>
          {canExport && (
            <Button type="button" variant="outline" className={TAP} onClick={exportCsv} disabled={exporting || loading}>
              <Icon name="download" size="sm" /> {exporting ? "Exporting" : "Export CSV"}
            </Button>
          )}
          <Button type="button" variant="outline" className={TAP} onClick={() => load(null)} disabled={loading}>
            <Icon name="refresh" size="sm" /> {loading ? "Loading" : "Refresh"}
          </Button>
        </>} />

      <Card className="tw:gap-3 tw:py-4">
        {/* On a phone the filters fold behind one button that says how many are on; desktop keeps the row */}
        <div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:md:hidden">
          <Button type="button" variant="outline" className={TAP} aria-expanded={filtersOpen} aria-controls="audit-filters" onClick={() => setFiltersOpen((o) => !o)}>
            <Icon name="tune" size="sm" /> Filters{chosen ? ` (${chosen} on)` : ""}
          </Button>
        </div>
        <CardContent id="audit-filters" className={`${filtersOpen ? "tw:grid" : "tw:hidden"} tw:gap-3 tw:px-4 tw:md:grid tw:sm:grid-cols-2 tw:lg:grid-cols-6`}>
          <Field label="Business" id="al-b">
            <NativeSelect id="al-b" value={filters.businessId} onChange={set("businessId")} className={TAP}>
              <NativeSelectOption value="">All businesses</NativeSelectOption>
              {businesses.map((b) => <NativeSelectOption key={b.id} value={b.id}>{b.name}</NativeSelectOption>)}
            </NativeSelect>
          </Field>
          <Field label="Action" id="al-a">
            <NativeSelect id="al-a" value={filters.auditAction} onChange={set("auditAction")} className={TAP}>
              <NativeSelectOption value="">All actions</NativeSelectOption>
              {ACTIONS.map((a) => <NativeSelectOption key={a.value} value={a.value}>{a.label}</NativeSelectOption>)}
            </NativeSelect>
          </Field>
          <Field label="Person" id="al-p">
            <NativeSelect id="al-p" value={filters.actorId} onChange={set("actorId")} className={TAP}>
              <NativeSelectOption value="">Everyone</NativeSelectOption>
              {people.map((p) => <NativeSelectOption key={p.id} value={p.id}>{p.email ?? "An admin without an email"}</NativeSelectOption>)}
            </NativeSelect>
          </Field>
          <Field label="Record" id="al-r">
            <NativeSelect id="al-r" value={filters.entityType} onChange={(e) => setFilters((f) => ({ ...f, entityType: e.target.value, entityId: "" }))} className={TAP}>
              <NativeSelectOption value="">Any record</NativeSelectOption>
              {RECORD_TYPES.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
              {filters.entityType && !RECORD_TYPES.some(([v]) => v === filters.entityType) && <NativeSelectOption value={filters.entityType}>{recordTypeLabel(filters.entityType)}</NativeSelectOption>}
            </NativeSelect>
          </Field>
          <Field label={`From (${zoneWords()})`} id="al-f">
            <Input id="al-f" type="date" value={filters.from} onChange={set("from")} max={filters.to || undefined} className={TAP} />
          </Field>
          <Field label={`To (${zoneWords()})`} id="al-t">
            <Input id="al-t" type="date" value={filters.to} onChange={set("to")} min={filters.from || undefined} className={TAP} />
          </Field>
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-4 tw:gap-y-2 tw:sm:col-span-2 tw:lg:col-span-6">
            <label className={`tw:inline-flex ${TAP} tw:items-center tw:gap-2 tw:text-sm`}>
              <Switch aria-label="Show system changes" checked={filters.system} onCheckedChange={(v) => setFilters((f) => ({ ...f, system: Boolean(v) }))} />
              Show system changes
            </label>
            <span className="tw:text-xs tw:text-muted-foreground">Automatic records the database writes; they name what changed, not the values. Hidden unless this is on.</span>
            {filters.entityId && (
              <Button type="button" variant="outline" className={TAP} onClick={() => setFilters((f) => ({ ...f, entityId: "" }))}>
                Only one record <Icon name="close" size="sm" />
              </Button>
            )}
            {chosen > 0 && <Button type="button" variant="link" className={`${TAP} tw:px-0`} onClick={() => setFilters({ ...NONE, system: filters.system })}>Clear filters ({chosen})</Button>}
          </div>
        </CardContent>
      </Card>

      <Notice>{notice}</Notice>
      {exportError && <LoadError title="The export didn't work" error={exportError} onRetry={exportCsv} />}
      {error && (
        <LoadError title="The audit log couldn't be read" error={error} onRetry={() => load(null)}>
          {logs.length ? (listKey !== key ? "The entries below are for the earlier filters." : "The entries below are from before the last refresh failed.") : null}
        </LoadError>
      )}
      {!error && stale && logs.length > 0 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" data-load="stale">These entries are for the earlier filters{loading ? "; the new list is loading" : ""}.</p>}

      {!logs.length ? (
        <Card>
          <CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
            <Icon name="manage_search" className="tw:text-muted-foreground" />
            {loading ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Loading the audit log.</p>
              : error ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Nothing to show until the audit log can be read.</p>
                : chosen ? (
                  <>
                    <h2 className="tw:m-0 tw:text-lg tw:font-semibold">No entries match these filters</h2>
                    <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Try a wider date range or clear the filters.</p>
                    <Button type="button" variant="outline" className={`${TAP} tw:mt-2`} onClick={() => setFilters({ ...NONE, system: filters.system })}>Clear filters</Button>
                  </>
                ) : (
                  <>
                    <h2 className="tw:m-0 tw:text-lg tw:font-semibold">No admin actions recorded yet</h2>
                    {!filters.system && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">System changes are hidden. Turn on Show system changes to see them.</p>}
                  </>
                )}
          </CardContent>
        </Card>
      ) : (
        <Card className={`tw:gap-0 tw:py-0 ${stale ? "tw:opacity-70" : ""}`}>
          <CardHeader className="tw:py-4">
            <CardTitle>{logs.length} entr{logs.length === 1 ? "y" : "ies"} shown</CardTitle>
            <CardDescription>Newest first. Times in {zoneWords()}. {filters.system ? "System changes are shown." : "System changes are hidden."}{canExport ? " Export downloads up to 10,000 entries for these filters, and the export is itself recorded." : ""}</CardDescription>
          </CardHeader>
          {/* Phone: one stacked row per entry; desktop: the table */}
          <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:border-t tw:p-0 tw:md:hidden">
            {logs.map((log) => (
              <li key={log.id}>
                <button type="button" onClick={() => setOpen(log.id)} className={`${TAP} tw:flex tw:w-full tw:flex-col tw:items-start tw:gap-0.5 tw:border-0 tw:bg-transparent tw:px-4 tw:py-3 tw:text-left`}>
                  <span className="tw:font-medium">{label(log.action)}</span>
                  <span className="tw:text-sm tw:text-muted-foreground">{log.actor ?? (log.user_id ? "Someone not shown here" : SYSTEM)}, {formatDateTime(log.created_at)}</span>
                  <span className="tw:text-sm tw:text-muted-foreground">{[recordTypeLabel(log.entity_type), log.business_id ? log.business_name ?? "Deleted business" : ""].filter(Boolean).join(", ")}</span>
                </button>
              </li>
            ))}
          </ul>
          <div className="tw:hidden tw:md:block">
            <Table>
              <TableHeader><TableRow>{["When", "Action", "Who", "Business", "Record", ""].map((h, i) => <TableHead key={i}>{h || <span className="tw:sr-only">Open</span>}</TableHead>)}</TableRow></TableHeader>
              <TableBody>
                {logs.map((log) => (
                  <TableRow key={log.id} className="tw:cursor-pointer" onClick={() => setOpen(log.id)}>
                    <TableCell className="tw:whitespace-nowrap tw:text-muted-foreground" title={fullDateTime(log.created_at)}>
                      <div>{formatDateTime(log.created_at)}</div>
                      {relative(log.created_at) && <div className="tw:text-xs">{relative(log.created_at)}</div>}
                    </TableCell>
                    <TableCell className="tw:max-w-[22rem] tw:whitespace-normal tw:font-medium">{label(log.action)}</TableCell>
                    <TableCell className="tw:max-w-[14rem] tw:truncate" title={log.actor ?? undefined}>{log.actor ?? (log.user_id ? "Someone not shown here" : SYSTEM)}</TableCell>
                    <TableCell>
                      {log.business_id ? (
                        <Button type="button" variant="link" className={`${TAP} tw:h-auto tw:max-w-[14rem] tw:truncate tw:px-0`} title={log.business_name ?? "Deleted business"}
                          onClick={(e) => { e.stopPropagation(); onOpenBusiness(log.business_id); }}>{log.business_name ?? "Deleted business"}</Button>
                      ) : <Empty />}
                    </TableCell>
                    <TableCell>{log.entity_type ? recordTypeLabel(log.entity_type) : <Empty />}</TableCell>
                    <TableCell className="tw:text-right">
                      <Button type="button" variant="ghost" className={TAP} onClick={(e) => { e.stopPropagation(); setOpen(log.id); }}>Open</Button>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
          {cursor && !stale && (
            <CardFooter className="tw:justify-center tw:border-t tw:py-3">
              <Button type="button" variant="outline" className={TAP} onClick={() => load(cursor)} disabled={loading}>{loading ? "Loading" : "Show older entries"}</Button>
            </CardFooter>
          )}
        </Card>
      )}
      {openLog && <EntryPanel log={openLog} onClose={() => setOpen(null)} onOpenBusiness={onOpenBusiness} onRecord={forRecord} />}
    </section>
  );
}

function EntryPanel({ log, onClose, onOpenBusiness, onRecord }) {
  const [raw, setRaw] = useState(false);
  const who = entryWho(log);
  return (
    <Sheet open onOpenChange={(o) => !o && onClose()}>
      <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-lg">
        <SheetHeader className="tw:pr-14">
          <SheetDescription>{fullDateTime(log.created_at)}</SheetDescription>
          <SheetTitle className="tw:text-lg">{label(log.action)}</SheetTitle>
        </SheetHeader>
        <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">
          <section>
            <h3 className="tw:m-0 tw:mb-1 tw:text-sm tw:font-semibold">Who and where</h3>
            <Facts rows={[
              ["Who", !who.person ? <>{SYSTEM}<div className="tw:text-xs tw:text-muted-foreground">A change made by the database or a deploy, not by a person.</div></>
                : <>{log.actor ?? "Someone not shown here"}{who.recordedByDatabase && <div className="tw:text-xs tw:text-muted-foreground">Their change, recorded automatically by the database.</div>}</>],
              ["When", fullDateTime(log.created_at)],
              ["Business", log.business_id ? log.business_name ?? "Deleted business" : null],
              ["Record", log.entity_type ? recordTypeLabel(log.entity_type) : null],
              ["IP address", log.ip_address || null],
              ["Browser", log.user_agent || null],
            ]} />
          </section>
          <section>
            <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">What changed</h3>
            <ChangeList log={log} />
            {/* the server left out what the ticket says (ticket_words_hidden): said in words, under the fields it names */}
            {ticketWordsHidden(log) && <p className="tw:m-0 tw:mt-2 tw:text-sm tw:text-muted-foreground">{TICKET_WORDS_NEED_SUPPORT}</p>}
          </section>
          {(log.old_data || log.new_data) && (
            <section>
              <Button type="button" variant="outline" className={TAP} aria-expanded={raw} onClick={() => setRaw((r) => !r)}>
                <Icon name={raw ? "expand_less" : "data_object"} size="sm" /> {raw ? "Hide the raw record" : "Show the raw record"}
              </Button>
              {raw && (
                <div className="tw:mt-3 tw:grid tw:gap-3">
                  {log.old_data && <div><h4 className="tw:m-0 tw:mb-1 tw:text-xs tw:font-semibold">Before</h4><pre className="tw:m-0 tw:max-h-72 tw:overflow-auto tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-xs">{JSON.stringify(log.old_data, null, 2)}</pre></div>}
                  {log.new_data && <div><h4 className="tw:m-0 tw:mb-1 tw:text-xs tw:font-semibold">{log.old_data ? "After" : "Recorded"}</h4><pre className="tw:m-0 tw:max-h-72 tw:overflow-auto tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-xs">{JSON.stringify(log.new_data, null, 2)}</pre></div>}
                </div>
              )}
              <p className="tw:m-0 tw:mt-2 tw:text-xs tw:text-muted-foreground">{ticketWordsHidden(log) ? "The raw record leaves out what the ticket says." : "The raw record is exactly what was stored, for checking."}</p>
            </section>
          )}
          {who.recordedByDatabase && (
            <Alert>
              <Icon name="info" size="sm" />
              <AlertDescription>A system record. These are hidden from the list unless Show system changes is on.</AlertDescription>
            </Alert>
          )}
        </div>
        <SheetFooter className="tw:flex-row tw:flex-wrap tw:justify-end">
          {log.business_id && <Button type="button" variant="outline" className={TAP} onClick={() => { onClose(); onOpenBusiness(log.business_id); }}><Icon name="storefront" size="sm" /> Open business</Button>}
          {log.entity_type && log.entity_id && <Button type="button" variant="outline" className={TAP} onClick={() => onRecord(log)}><Icon name="filter_list" size="sm" /> Entries for this record</Button>}
          <Button type="button" className={TAP} onClick={onClose}>Close</Button>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  );
}
