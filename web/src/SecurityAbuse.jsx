import { useCallback, useEffect, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { humanize } from "./copy/labels";
import { friendlyError } from "./admin/adminOps";
import { formatInstant, viewerZone } from "./lib/time";
import { navigate } from "./router";
import { Empty, Facts, Field, Heading, LoadError, Notice, Stat, TAP, TabRow } from "./admin/secaudit/parts.jsx";
import { POLICY, TABS, blockedText, cardPolicy, rebaseForm, tabFrom } from "./admin/secaudit/security.js";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";

// Admin > Security and abuse, in the owner's UI Kit (owner approved mock-up, 20 Dec 2026; web/src/dev/KitSecurityAudit.jsx).
// Spam and abuse across every business: totals, where it's coming from, which businesses have protection on, and one
// Rules tab with the platform defaults new businesses start with, the platform wide block rules and the spam automation.
// Senders are masked and no message text, transcript or note is sent to this page; each business reviews its own
// incidents in its CRM. Every change here is checked on the server (security.manage / platform.configure) and audited.

const CHANNEL = { call: "Calls", sms: "Texts", email: "Email", booking: "Bookings", web: "Web", other: "Other" };
const STATUS = {
  new: ["warning", "New"], under_review: ["warning", "Under review"], escalated: ["danger", "Escalated"],
  confirmed_spam: ["danger", "Confirmed spam"], false_positive: ["success", "Not spam"], resolved: ["neutral", "Resolved"],
};
const RISK = { high: "danger", medium: "warning", low: "neutral" };
// "High risk, score 82"
const riskText = (level, score) => `${String(level ?? "").charAt(0).toUpperCase()}${String(level ?? "").slice(1)} risk, score ${score}`;
const ACTION = { allowed: "Allowed", flagged: "Flagged", held: "Held for review", screened: "Screened", restricted: "Restricted", blocked: "Blocked" };
const REASON = {
  blocklisted: "On a block list", allowlisted: "On the allow list", repeat_contact: "Repeated contact", flood: "Flooding", suspicious_link: "Suspicious link", many_links: "Many links",
  spam_phrase: "Spam wording", ai_manipulation: "Tried to manipulate the AI receptionist", provider_flag: "Flagged by provider", no_caller_id: "No caller ID",
  booking_limit: "Too many bookings",
};
const when = (v) => (v ? formatInstant(v, viewerZone(), { label: true }) : null);   // the viewer's zone, labelled (AA23)
const PERIODS = [[1, "Last 24 hours"], [7, "Last 7 days"], [30, "Last 30 days"], [90, "Last 90 days"]];

function NotSetUp({ onRetry }) {
  return (
    <Card>
      <CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
        <span className="tw:grid tw:size-12 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]"><Icon name="shield" /></span>
        <h2 className="tw:m-0 tw:text-lg tw:font-semibold">Spam protection isn&apos;t set up on this server yet</h2>
        <p className="tw:m-0 tw:max-w-prose tw:text-sm tw:text-muted-foreground">The spam protection update hasn&apos;t been applied to the database, so there&apos;s nothing to show. A Zella Voice owner applies it through a deploy; nothing here needs doing until then.</p>
        <Button type="button" variant="outline" className={`${TAP} tw:mt-2`} onClick={onRetry}><Icon name="refresh" size="sm" /> Check again</Button>
      </CardContent>
    </Card>
  );
}

function ViewOnly({ children }) {
  return (
    <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
      <Icon name="visibility" size="sm" />
      <AlertTitle>View only</AlertTitle>
      <AlertDescription>{children}</AlertDescription>
    </Alert>
  );
}

export default function SecurityAbuse({ permissions, onOpenBusiness }) {
  // Only what the server said this admin may do; no list means nothing (the server checks every action again).
  const can = (p) => Array.isArray(permissions) && permissions.includes(p);
  const [tab, setTabState] = useState(() => (typeof window === "undefined" ? "overview" : tabFrom(window.location.hash)));
  const [days, setDays] = useState(30);
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const setTab = (key) => {
    setTabState(key);
    setNotice("");
    if (typeof window !== "undefined") window.history.replaceState(window.history.state, "", `${window.location.pathname}${window.location.search}#${key}`);
  };
  // an old tab name in the address is corrected to its tab
  useEffect(() => {
    if (typeof window === "undefined") return;
    const key = window.location.hash.replace(/^#/, "");
    if (key && key !== tab) window.history.replaceState(window.history.state, "", `${window.location.pathname}${window.location.search}#${tab}`);
  }, [tab]);

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      setData(await callOwnerFunction("spam_admin_overview", { days }));
    } catch (err) {
      setError(friendlyError(err));   // the last answer stays on screen, said to be from before
    } finally {
      setLoading(false);
    }
  }, [days]);
  useEffect(() => { load(); }, [load]);

  const t = data?.totals ?? {};
  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <Heading title="Security and abuse"
        text="Spam and abuse across every business. Senders are partly hidden; message text, transcripts and notes never show here. Each business reviews its own incidents in its app."
        actions={<>
          <NativeSelect aria-label="Period" value={days} onChange={(e) => setDays(Number(e.target.value))} className={TAP}>
            {PERIODS.map(([d, l]) => <NativeSelectOption key={d} value={d}>{l}</NativeSelectOption>)}
          </NativeSelect>
          <Button type="button" variant="outline" className={TAP} onClick={load} disabled={loading}><Icon name="refresh" size="sm" /> {loading ? "Loading" : "Refresh"}</Button>
        </>} />

      {error && <LoadError title="Security and abuse couldn't be read" error={error} onRetry={load}>{data ? "The figures below are from before." : null}</LoadError>}
      <Notice>{notice}</Notice>
      {!data && loading && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Loading security and abuse.</p>}
      {data && !data.available && <NotSetUp onRetry={load} />}

      {data?.available && (
        <>
          <TabRow label="Security and abuse sections" idPrefix="sa" tabs={TABS} current={tab} onSelect={setTab} />
          <div role="tabpanel" aria-labelledby={`sa-tab-${tab}`} className="tw:flex tw:flex-col tw:gap-4">
            {tab === "overview" && (
              <>
                <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2 tw:lg:grid-cols-3">
                  <Stat label="Incidents" value={t.incidents ?? 0} icon="gpp_maybe" tone="warning" />
                  <Stat label="Waiting for review" value={t.open ?? 0} icon="pending_actions" tone="warning" />
                  <Stat label="High risk" value={t.high ?? 0} icon="report" tone="danger" />
                  <Stat label="Blocked or screened" value={t.blocked ?? 0} icon="block" tone="danger" />
                  <Stat label="Confirmed spam" value={t.confirmed ?? 0} icon="verified" tone="success" />
                  <Stat label="Marked not spam" value={t.false_positive ?? 0} icon="undo" />
                </div>
                <Overview data={data} onOpenBusiness={onOpenBusiness} />
              </>
            )}
            {tab === "incidents" && <Incidents days={days} onOpenBusiness={onOpenBusiness} onBlocked={setNotice} canManage={can("security.manage")} />}
            {tab === "coverage" && <Coverage rows={data.coverage} onOpenBusiness={onOpenBusiness} />}
            {tab === "rules" && (
              <>
                {!can("platform.configure") && !can("security.manage") && (
                  <ViewOnly>Your admin role can see these rules but not change them. A Zella Voice owner, or an admin who manages security, can.</ViewOnly>
                )}
                <h2 className="tw:m-0 tw:text-lg tw:font-semibold">Platform defaults</h2>
                <Policy policy={data.policy} canSave={can("platform.configure")} onSaved={(m) => { setNotice(m); load(); }} />
                <h2 className="tw:m-0 tw:mt-2 tw:text-lg tw:font-semibold">Block rules</h2>
                <Rules canManage={can("security.manage")} onChanged={setNotice} />
                <h2 className="tw:m-0 tw:mt-2 tw:text-lg tw:font-semibold">Automation</h2>
                <Automation info={data.automation} canSave={can("platform.configure")} onSaved={(m) => { setNotice(m); load(); }} />
              </>
            )}
          </div>
        </>
      )}
    </section>
  );
}

function ListRows({ children }) {
  return <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{children}</ul>;
}

function Overview({ data, onOpenBusiness }) {
  const t = data.totals ?? {};
  const reviewed = (t.confirmed ?? 0) + (t.false_positive ?? 0);
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
      <Card>
        <CardHeader><CardTitle>Detection accuracy</CardTitle><CardDescription>How often businesses agreed with what was flagged. Many &quot;not spam&quot; answers mean the defaults are too strict.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-wrap tw:items-baseline tw:gap-3">
          {reviewed ? (
            <>
              <span className="tw:text-3xl tw:font-semibold">{t.accuracy}%</span>
              <span className="tw:text-sm tw:text-muted-foreground">Of {reviewed} incident{reviewed === 1 ? "" : "s"} businesses reviewed, {t.confirmed} were spam and {t.false_positive} were not.</span>
            </>
          ) : (
            <>
              <span className="tw:text-3xl tw:font-semibold"><Empty /></span>
              <span className="tw:text-sm tw:text-muted-foreground">No incidents reviewed in this period.</span>
            </>
          )}
        </CardContent>
      </Card>
      <Card>
        <CardHeader><CardTitle>By channel</CardTitle></CardHeader>
        <CardContent>
          <ListRows>
            {Object.entries(CHANNEL).map(([key, label]) => (
              <li key={key} className="tw:flex tw:justify-between tw:py-2 tw:text-sm"><span>{label}</span><strong>{data.by_channel?.[key] ?? 0}</strong></li>
            ))}
          </ListRows>
        </CardContent>
      </Card>
      <Card>
        <CardHeader><CardTitle>Most affected businesses</CardTitle></CardHeader>
        <CardContent>
          {data.top?.length ? (
            <ListRows>
              {data.top.map((b) => (
                <li key={b.business_id} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-1 tw:text-sm">
                  <Button type="button" variant="link" className={`${TAP} tw:h-auto tw:px-0`} onClick={() => onOpenBusiness(b.business_id)}>{b.name}</Button>
                  <span className="tw:text-muted-foreground">{b.high} high, {b.open} open</span>
                  <strong>{b.total}</strong>
                </li>
              ))}
            </ListRows>
          ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No incidents in this period.</p>}
        </CardContent>
      </Card>
      <Card>
        <CardHeader><CardTitle>Open abuse alerts</CardTitle><CardDescription>Floods and call volume. These also appear in Operations, Health.</CardDescription></CardHeader>
        <CardContent>
          {data.alerts?.length ? (
            <ListRows>
              {data.alerts.map((a) => (
                <li key={a.id} className="tw:flex tw:items-start tw:justify-between tw:gap-3 tw:py-2 tw:text-sm">
                  <span className="tw:min-w-0">
                    <strong className="tw:font-medium">{a.title}</strong>
                    <span className="tw:block tw:text-muted-foreground">{a.business_name ? `${a.business_name}, ` : ""}{a.detail}{when(a.last_seen_at) ? `, ${when(a.last_seen_at)}` : ""}</span>
                  </span>
                  <StatusBadge tone={a.status === "open" ? "warning" : "neutral"}>{humanize(a.status)}</StatusBadge>
                </li>
              ))}
            </ListRows>
          ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No open flood or call volume alerts.</p>}
        </CardContent>
      </Card>
    </div>
  );
}

function Pick({ id, label, value, onChange, options }) {
  return (
    <Field label={label} id={id}>
      <NativeSelect id={id} value={value} onChange={(e) => onChange(e.target.value)} className={TAP}>
        {options.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
      </NativeSelect>
    </Field>
  );
}

function Incidents({ days, onOpenBusiness, onBlocked, canManage }) {
  const [filters, setFilters] = useState({ channel: "", status: "", risk_level: "", businessId: "" });
  const [page, setPage] = useState(0);
  const [res, setRes] = useState(null);
  const [error, setError] = useState("");
  const [open, setOpen] = useState(null);
  const [tick, setTick] = useState(0);

  useEffect(() => {
    let live = true;
    setError("");
    callOwnerFunction("spam_admin_incidents", { days, page, ...filters })
      .then((r) => live && setRes(r))
      .catch((err) => live && setError(friendlyError(err)));
    return () => { live = false; };
  }, [days, page, filters, tick]);

  const set = (k, v) => { setFilters((f) => ({ ...f, [k]: v })); setPage(0); };
  const rows = res?.rows ?? [];
  const pages = Math.max(1, Math.ceil((res?.total ?? 0) / 50));
  const bizName = filters.businessId ? rows.find((r) => r.business_id === filters.businessId)?.business_name ?? "This business" : null;
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4">
        <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:md:grid-cols-4">
          <Pick id="sa-ch" label="Channel" value={filters.channel} onChange={(v) => set("channel", v)} options={[["", "All channels"], ...Object.entries(CHANNEL)]} />
          <Pick id="sa-st" label="Status" value={filters.status} onChange={(v) => set("status", v)} options={[["", "All statuses"], ...Object.entries(STATUS).map(([k, [, l]]) => [k, l])]} />
          <Pick id="sa-ri" label="Risk" value={filters.risk_level} onChange={(v) => set("risk_level", v)} options={[["", "Any risk"], ["high", "High"], ["medium", "Medium"], ["low", "Low"]]} />
          {filters.businessId && (
            <Field label="Business" id="sa-bz">
              <Button id="sa-bz" type="button" variant="outline" className={`${TAP} tw:justify-between`} onClick={() => set("businessId", "")} aria-label={`Show every business, not only ${bizName}`}>
                <span className="tw:truncate">{bizName}</span><Icon name="close" size="sm" />
              </Button>
            </Field>
          )}
        </div>
      </CardHeader>
      {error && <div className="tw:px-4 tw:pb-4"><LoadError title="Incidents couldn't be read" error={error} onRetry={() => setTick((n) => n + 1)} /></div>}
      {!res && !error && <p className="tw:m-0 tw:border-t tw:px-4 tw:py-6 tw:text-sm tw:text-muted-foreground" role="status">Loading incidents.</p>}
      {res && !rows.length && (
        <div className="tw:border-t tw:px-4 tw:py-8 tw:text-center">
          <p className="tw:m-0 tw:font-medium">No incidents match</p>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Nothing was flagged for these filters in this period.</p>
        </div>
      )}
      {rows.length > 0 && (
        <>
          <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:border-t tw:p-0 tw:md:hidden">
            {rows.map((r) => {
              const [tone, label] = STATUS[r.status] ?? ["neutral", humanize(r.status)];
              return (
                <li key={r.id}>
                  <button type="button" onClick={() => setOpen(r.id)} className={`${TAP} tw:flex tw:w-full tw:flex-col tw:items-start tw:gap-1 tw:border-0 tw:bg-transparent tw:px-4 tw:py-3 tw:text-left`}>
                    <span className="tw:font-medium">{CHANNEL[r.channel] ?? humanize(r.channel)} from {r.sender}</span>
                    <span className="tw:text-sm tw:text-muted-foreground">{r.business_name}, {when(r.last_seen_at) ?? <Empty />}</span>
                    <span className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone={RISK[r.risk_level]}>{riskText(r.risk_level, r.risk_score)}</StatusBadge><StatusBadge tone={tone}>{label}</StatusBadge></span>
                  </button>
                </li>
              );
            })}
          </ul>
          <div className="tw:hidden tw:md:block">
            <Table>
              <TableHeader>
                <TableRow>{["Business", "Channel", "Sender", "Risk", "What happened", "Status", "Last seen"].map((h) => <TableHead key={h}>{h}</TableHead>)}</TableRow>
              </TableHeader>
              <TableBody>
                {rows.map((r) => {
                  const [tone, label] = STATUS[r.status] ?? ["neutral", humanize(r.status)];
                  return (
                    <TableRow key={r.id} className="tw:cursor-pointer" onClick={() => setOpen(r.id)}>
                      <TableCell>
                        <Button type="button" variant="link" className={`${TAP} tw:h-auto tw:px-0`} title="Show only this business"
                          onClick={(e) => { e.stopPropagation(); set("businessId", r.business_id); }}>{r.business_name}</Button>
                      </TableCell>
                      <TableCell>{CHANNEL[r.channel] ?? humanize(r.channel)}</TableCell>
                      <TableCell>
                        <Button type="button" variant="link" className={`${TAP} tw:h-auto tw:px-0`} onClick={(e) => { e.stopPropagation(); setOpen(r.id); }}>{r.sender}</Button>
                        {r.occurrences > 1 && <span className="tw:text-xs tw:text-muted-foreground"> {r.occurrences} contacts</span>}
                      </TableCell>
                      <TableCell><StatusBadge tone={RISK[r.risk_level]}>{riskText(r.risk_level, r.risk_score)}</StatusBadge></TableCell>
                      <TableCell>{ACTION[r.action] ?? humanize(r.action)}</TableCell>
                      <TableCell><StatusBadge tone={tone}>{label}</StatusBadge></TableCell>
                      <TableCell className="tw:whitespace-nowrap tw:text-muted-foreground">{when(r.last_seen_at) ?? <Empty />}</TableCell>
                    </TableRow>
                  );
                })}
              </TableBody>
            </Table>
          </div>
        </>
      )}
      {res && (
        <CardFooter className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:py-3">
          <span className="tw:text-sm tw:text-muted-foreground">{res.total ?? 0} incident{res.total === 1 ? "" : "s"}, newest first. Page {page + 1} of {pages}.</span>
          {pages > 1 && (
            <div className="tw:flex tw:gap-2">
              <Button type="button" variant="outline" className={TAP} disabled={page === 0} onClick={() => setPage(page - 1)}>Previous</Button>
              <Button type="button" variant="outline" className={TAP} disabled={page + 1 >= pages} onClick={() => setPage(page + 1)}>Next</Button>
            </div>
          )}
        </CardFooter>
      )}
      {open && <IncidentPanel id={open} onClose={() => setOpen(null)} onOpenBusiness={onOpenBusiness} onBlocked={canManage ? (m) => { setOpen(null); onBlocked(m); } : null} />}
    </Card>
  );
}

const EVENT = { detected: "Detected", occurrence: "Contacted again", status: "Status changed", note: "Note added", assigned: "Assigned", listed: "Added to a list", unlisted: "Removed from a list", notified: "Team notified" };

function IncidentPanel({ id, onClose, onOpenBusiness, onBlocked }) {
  const [res, setRes] = useState(null);
  const [asking, setAsking] = useState(false);
  const [error, setError] = useState("");
  const [tick, setTick] = useState(0);
  useEffect(() => {
    let live = true;
    callOwnerFunction("spam_admin_incident", { incidentId: id }).then((r) => live && setRes(r)).catch((err) => live && setError(friendlyError(err)));
    return () => { live = false; };
  }, [id, tick]);
  const inc = res?.incident;
  const status = inc ? (STATUS[inc.status] ?? ["neutral", humanize(inc.status)]) : null;
  return (
    <Sheet open onOpenChange={(o) => !o && onClose()}>
      <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-lg">
        <SheetHeader className="tw:pr-14">
          {inc && <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone={RISK[inc.risk_level]}>{riskText(inc.risk_level, inc.risk_score)}</StatusBadge><StatusBadge tone={status[0]}>{status[1]}</StatusBadge></div>}
          <SheetTitle className="tw:text-lg">{inc ? `${CHANNEL[inc.channel] ?? humanize(inc.channel)} from ${inc.sender}` : "Incident"}</SheetTitle>
          <SheetDescription>{inc ? `${inc.business_name ?? "The business"}. Only the end of the sender shows; message text stays with the business.` : "Getting the incident."}</SheetDescription>
        </SheetHeader>
        <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">
          {error && <LoadError title="The incident couldn't be read" error={error} onRetry={() => { setError(""); setTick((n) => n + 1); }} />}
          {!inc && !error && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Loading. This takes a moment.</p>}
          {inc && (
            <>
              <section>
                <h3 className="tw:m-0 tw:mb-1 tw:text-sm tw:font-semibold">Summary</h3>
                <Facts rows={[["Business", inc.business_name], ["Channel", CHANNEL[inc.channel] ?? humanize(inc.channel)], ["What happened", ACTION[inc.action] ?? humanize(inc.action)],
                  ["Contacts", `${inc.occurrences} in this incident`], ["First seen", when(inc.first_seen_at)], ["Last seen", when(inc.last_seen_at)]]} />
              </section>
              <section>
                <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">Why it was flagged</h3>
                {(inc.reasons ?? []).length ? (
                  <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
                    {inc.reasons.map((r, i) => (
                      <li key={i} className="tw:flex tw:gap-2 tw:text-sm"><Icon name="flag" size="sm" className="tw:mt-0.5 tw:text-[var(--zella-warning)]" />{r.label ?? REASON[r.code] ?? humanize(r.code)}{r.points ? ` (plus ${r.points} points)` : ""}</li>
                    ))}
                  </ul>
                ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No signals recorded.</p>}
              </section>
              <section>
                <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">History</h3>
                {(res.events ?? []).length ? (
                  <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:border-0 tw:border-l tw:border-solid tw:border-border tw:p-0 tw:pl-4">
                    {res.events.map((e, i) => (
                      <li key={i} className="tw:text-sm">
                        <strong className="tw:font-medium">{EVENT[e.kind] ?? humanize(e.kind)}{e.to_status && <>, now {(STATUS[e.to_status] ?? [null, humanize(e.to_status)])[1]}</>}{e.detail?.list && <> ({e.detail.list} list, {CHANNEL[e.detail.channel] ?? e.detail.channel})</>}</strong>
                        <div className="tw:text-muted-foreground">{e.by_team ? "By the business team" : "Automatic"}{when(e.created_at) ? `, ${when(e.created_at)}` : ""}{e.has_note ? ", note kept private to the business" : ""}</div>
                      </li>
                    ))}
                  </ol>
                ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No history recorded.</p>}
              </section>
              <Alert>
                <Icon name="storefront" size="sm" />
                <AlertTitle>Reviewed by the business</AlertTitle>
                <AlertDescription>The business marks it spam or not spam in its own app. Block everywhere adds a platform rule that blocks this sender for every business; the full sender stays on the server.</AlertDescription>
              </Alert>
            </>
          )}
        </div>
        <SheetFooter className="tw:flex-row tw:flex-wrap tw:justify-end">
          <Button type="button" variant="outline" className={TAP} onClick={onClose}>Close</Button>
          {inc && <Button type="button" variant="outline" className={TAP} onClick={() => { onClose(); onOpenBusiness(inc.business_id); }}><Icon name="storefront" size="sm" /> Open business</Button>}
          {inc && onBlocked && <Button type="button" className={TAP} onClick={() => setAsking(true)}><Icon name="block" size="sm" /> Block everywhere</Button>}
        </SheetFooter>
      </SheetContent>
      {asking && inc && <BlockConfirm inc={inc} onClose={() => setAsking(false)} onBlocked={(m) => { setAsking(false); onBlocked(m); }} />}
    </Sheet>
  );
}

// Block everywhere (owner, 20 Dec 2026): asks first, with a reason for the audit log; the server reads the full sender
// from the incident, so only the incident's id goes from here.
function BlockConfirm({ inc, onClose, onBlocked }) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function block() {
    setBusy(true);
    setError("");
    try {
      const r = await callOwnerFunction("spam_admin_incident_block", { incidentId: inc.id, reason: reason.trim() });
      onBlocked(blockedText(r));
    } catch (err) {
      setError(friendlyError(err));
      setBusy(false);
    }
  }
  return (
    <Dialog open onOpenChange={(o) => !o && !busy && onClose()}>
      <DialogContent className="tw:max-h-[90vh] tw:overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Block this sender for every business?</DialogTitle>
          <DialogDescription>
            {CHANNEL[inc.channel] ?? humanize(inc.channel)} from {inc.sender} is blocked for every Zella Voice business until the rule is removed on the Rules tab. A business can&apos;t override a platform rule. Your reason goes in the audit log.
          </DialogDescription>
        </DialogHeader>
        <Field label="Why" hint="3 to 300 characters. Kept in the audit log." id="sa-block-r">
          <Textarea id="sa-block-r" rows={3} value={reason} maxLength={300} disabled={busy} onChange={(e) => setReason(e.target.value)} />
        </Field>
        {error && <p className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">Not blocked: {error}</p>}
        <DialogFooter className="tw:gap-2">
          <Button type="button" variant="outline" className={TAP} disabled={busy} onClick={onClose}>Cancel</Button>
          <Button type="button" variant="destructive" className={TAP} disabled={busy || reason.trim().length < 3} onClick={block}><Icon name="block" size="sm" /> {busy ? "Blocking" : "Block everywhere"}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

function Coverage({ rows, onOpenBusiness }) {
  const [filter, setFilter] = useState("all");
  const all = rows ?? [];
  const off = all.filter((r) => r.protection === "off").length;
  const list = all.filter((r) => filter === "all" || (filter === "off" ? r.protection === "off" : r.protection !== "off"));
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4">
        <CardTitle>Protection by business</CardTitle>
        <CardDescription>&quot;On by default&quot; means the business hasn&apos;t changed its spam settings and uses the platform defaults.</CardDescription>
        <CardAction>
          <Pick id="sa-cov" label="Show" value={filter} onChange={setFilter}
            options={[["all", `All businesses (${all.length})`], ["on", `Protection on (${all.length - off})`], ["off", `Protection off (${off})`]]} />
        </CardAction>
      </CardHeader>
      {list.length ? (
        <Table>
          <TableHeader><TableRow>{["Business", "Protection", "Suspicious callers", "Last changed"].map((h) => <TableHead key={h}>{h}</TableHead>)}</TableRow></TableHeader>
          <TableBody>
            {list.map((r) => (
              <TableRow key={r.business_id}>
                <TableCell>
                  <Button type="button" variant="link" className={`${TAP} tw:h-auto tw:px-0`} onClick={() => onOpenBusiness(r.business_id)}>{r.name}</Button>
                  <div className="tw:text-xs tw:text-muted-foreground">{r.suspended ? "Suspended" : r.status ? humanize(r.status) : ""}</div>
                </TableCell>
                <TableCell><StatusBadge tone={r.protection === "off" ? "danger" : "success"}>{r.protection === "off" ? "Off" : r.protection === "on" ? "On" : "On by default"}</StatusBadge></TableCell>
                <TableCell>{r.call_screening === "screen" ? "Screened by the AI receptionist" : "Flagged for review"}</TableCell>
                <TableCell className="tw:whitespace-nowrap tw:text-muted-foreground">{when(r.updated_at) ?? <Empty />}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      ) : <p className="tw:m-0 tw:border-t tw:px-4 tw:py-6 tw:text-sm tw:text-muted-foreground">No businesses here.</p>}
    </Card>
  );
}

function PolicyCard({ title, text, fields, policy, canSave, onSaved }) {
  const initial = () => Object.fromEntries(fields.map(([k]) => [k, policy?.[k] ?? ""]));
  const [form, setForm] = useState(initial);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  // a reload keeps this card's unsaved edits and refreshes only the fields left as they were
  const [seen, setSeen] = useState(policy);
  if (seen !== policy) {
    setSeen(policy);
    setForm((f) => rebaseForm(seen, policy, fields, f));
  }
  const dirty = fields.some(([k]) => String(form[k] ?? "") !== String(policy?.[k] ?? ""));
  async function save() {
    setBusy(true);
    setError("");
    try {
      // one server save, with only this card's values changed (another card's unsaved edits are never sent)
      await callOwnerFunction("spam_admin_policy_save", { policy: cardPolicy(policy, fields, form) });
      onSaved(`${title} saved. Businesses that haven't changed their own spam settings use them straight away.`);
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }
  return (
    <Card>
      <CardHeader><CardTitle>{title}</CardTitle><CardDescription>{text}</CardDescription></CardHeader>
      <CardContent className="tw:divide-y tw:divide-border">
        {fields.map(([k, label, unit]) => {
          const id = `sa-pol-${k}`;
          return (
            <div key={k} className="tw:grid tw:gap-2 tw:py-3 tw:first:pt-0 tw:sm:grid-cols-[minmax(0,1fr)_12rem] tw:sm:items-center">
              <Label htmlFor={id} className="tw:font-normal">{label}</Label>
              <div className="tw:flex tw:items-center tw:gap-2">
                <Input id={id} type="number" min={0} value={form[k] ?? ""} disabled={!canSave || busy} className={`${TAP} tw:w-24`}
                  onChange={(e) => setForm({ ...form, [k]: e.target.value })} />
                <span className="tw:text-sm tw:text-muted-foreground">{unit}</span>
              </div>
            </div>
          );
        })}
        {error && <p className="tw:m-0 tw:pt-3 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">Not saved: {error}</p>}
      </CardContent>
      {canSave && (
        <CardFooter className="tw:flex-wrap tw:gap-2 tw:border-t">
          <p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:text-xs tw:text-muted-foreground">{dirty ? "You have unsaved changes." : "New businesses start with these. A business can set its own. Each save is in the audit log."}</p>
          <Button type="button" variant="ghost" className={TAP} disabled={!dirty || busy} onClick={() => setForm(initial())}>Reset</Button>
          <Button type="button" className={TAP} disabled={!dirty || busy} onClick={save}>{busy ? "Saving" : "Save changes"}</Button>
        </CardFooter>
      )}
    </Card>
  );
}

function Policy({ policy, canSave, onSaved }) {
  return (
    <>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Defaults for every business. A business that saves its own limits in its spam settings keeps its own; score bands, alert levels and keeping always come from here.</p>
      {POLICY.map(([title, text, fields]) => (
        <PolicyCard key={title} title={title} text={text} fields={fields} policy={policy} canSave={canSave} onSaved={onSaved} />
      ))}
    </>
  );
}

function Rules({ canManage, onChanged }) {
  const [rules, setRules] = useState(null);
  const [error, setError] = useState("");
  const [loadError, setLoadError] = useState("");
  const [form, setForm] = useState({ value: "", channel: "all", reason: "", hours: "" });
  const [busy, setBusy] = useState(false);
  const [removing, setRemoving] = useState(null);

  const load = useCallback(() => {
    callOwnerFunction("spam_admin_rules").then((r) => { setLoadError(""); setRules(r.rules ?? []); }).catch((err) => setLoadError(friendlyError(err)));
  }, []);
  useEffect(() => { load(); }, [load]);

  async function add(e) {
    e.preventDefault();
    setBusy(true);
    setError("");
    try {
      await callOwnerFunction("spam_admin_rule_add", { ...form, hours: form.hours ? Number(form.hours) : null });
      onChanged("Rule added. It applies to every business straight away.");
      setForm({ value: "", channel: "all", reason: "", hours: "" });
      load();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }

  async function remove(rule) {
    setBusy(true);
    setError("");
    try {
      await callOwnerFunction("spam_admin_rule_remove", { ruleId: rule.id });
      onChanged("Rule removed.");
      setRemoving(null);
      load();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }

  // Phone numbers go with calls or texts, addresses with email; switch the channel to match what's typed.
  function setValue(value) {
    const v = value.trim();
    const isAddress = v.includes("@") || /[a-z]\.[a-z]{2,}$/i.test(v);
    const channel = isAddress && ["call", "sms"].includes(form.channel) ? "email" : !isAddress && /\d{7}/.test(v.replace(/\D/g, "")) && form.channel === "email" ? "call" : form.channel;
    setForm({ ...form, value, channel });
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle>Global block rules</CardTitle>
        <CardDescription>Blocks a phone number, email or domain for every business. A business can&apos;t override a platform rule, so use this sparingly. Each rule needs a reason and is written to the audit log.</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {canManage && (
          <form className="tw:grid tw:gap-3 tw:md:grid-cols-[minmax(0,1.4fr)_minmax(0,0.8fr)_minmax(0,0.8fr)]" onSubmit={add}>
            <Field label="Phone, email or domain" id="br-v"><Input id="br-v" value={form.value} onChange={(e) => setValue(e.target.value)} placeholder="For example spam.example.com" maxLength={254} className={TAP} /></Field>
            <Pick id="br-c" label="Channel" value={form.channel} onChange={(v) => setForm({ ...form, channel: v })}
              options={[["all", "Every channel"], ["call", "Calls"], ["sms", "Texts"], ["email", "Email"], ["booking", "Bookings"]]} />
            <Pick id="br-h" label="How long" value={form.hours} onChange={(v) => setForm({ ...form, hours: v })}
              options={[["", "Until removed"], ["24", "24 hours"], ["168", "7 days"], ["720", "30 days"]]} />
            <div className="tw:md:col-span-3">
              <Field label="Reason" hint="3 to 300 characters. Kept in the audit log." id="br-r"><Input id="br-r" value={form.reason} maxLength={300} onChange={(e) => setForm({ ...form, reason: e.target.value })} className={TAP} /></Field>
            </div>
            <div className="tw:flex tw:justify-end tw:md:col-span-3">
              <Button type="submit" className={TAP} disabled={busy || !form.value.trim() || form.reason.trim().length < 3}><Icon name="block" size="sm" /> Add rule</Button>
            </div>
          </form>
        )}
        {error && <p className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">{error}</p>}
        {loadError && <LoadError title="Block rules couldn't be read" error={loadError} onRetry={load} />}
        {!rules && !loadError && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Loading rules.</p>}
        {rules && !rules.length && (
          <div className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:p-6 tw:text-center">
            <Icon name="shield" className="tw:text-muted-foreground" />
            <p className="tw:m-0 tw:mt-2 tw:font-medium">No global block rules</p>
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Every business uses its own block list and the defaults above.</p>
          </div>
        )}
        {rules && rules.length > 0 && (
          <>
          {/* Phone: one stacked row per rule, Remove in reach; desktop: the table */}
          <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:md:hidden">
            {rules.map((r) => (
              <li key={r.id} className="tw:flex tw:flex-col tw:gap-1 tw:py-3">
                <strong className="tw:font-medium tw:break-all">{r.value}</strong>
                <span className="tw:text-sm tw:text-muted-foreground">{humanize(r.value_type)}{r.from_incident ? ", from an incident" : ""}, {r.channel === "all" ? "every channel" : (CHANNEL[r.channel] ?? humanize(r.channel)).toLowerCase()}. {r.expires_at ? `Ends ${when(r.expires_at)}` : "Until removed"}.</span>
                <span className="tw:text-sm">{r.reason}</span>
                {when(r.created_at) && <span className="tw:text-xs tw:text-muted-foreground">Added {when(r.created_at)}</span>}
                {canManage && <Button type="button" variant="outline" className={`${TAP} tw:self-start`} onClick={() => setRemoving(r)}>Remove</Button>}
              </li>
            ))}
          </ul>
          <div className="tw:hidden tw:md:block">
          <Table>
            <TableHeader><TableRow>{["Value", "Channel", "Reason", "Ends", "Added", ""].map((h, i) => <TableHead key={i}>{h}</TableHead>)}</TableRow></TableHeader>
            <TableBody>
              {rules.map((r) => (
                <TableRow key={r.id}>
                  <TableCell><strong className="tw:font-medium">{r.value}</strong><div className="tw:text-xs tw:text-muted-foreground">{humanize(r.value_type)}{r.from_incident ? ", from an incident" : ""}</div></TableCell>
                  <TableCell>{r.channel === "all" ? "Every channel" : CHANNEL[r.channel] ?? humanize(r.channel)}</TableCell>
                  <TableCell className="tw:whitespace-normal">{r.reason}</TableCell>
                  <TableCell>{r.expires_at ? when(r.expires_at) : "Until removed"}</TableCell>
                  <TableCell className="tw:whitespace-nowrap tw:text-muted-foreground">{when(r.created_at) ?? <Empty />}</TableCell>
                  <TableCell className="tw:text-right">{canManage && <Button type="button" variant="outline" className={TAP} onClick={() => setRemoving(r)}>Remove</Button>}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
          </div>
          </>
        )}
      </CardContent>
      {removing && (
        <Sheet open onOpenChange={(o) => !o && !busy && setRemoving(null)}>
          <SheetContent side="right" className="tw:w-full tw:sm:max-w-md">
            <SheetHeader><SheetTitle>Remove the rule for {removing.value}?</SheetTitle>
              <SheetDescription>Contacts from {removing.value} will reach every business again, unless a business has blocked it itself.</SheetDescription></SheetHeader>
            {error && <p className="tw:m-0 tw:px-4 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">{error}</p>}
            <SheetFooter className="tw:flex-row tw:justify-end">
              <Button type="button" variant="outline" className={TAP} data-safe onClick={() => setRemoving(null)} disabled={busy}>Go back</Button>
              <Button type="button" variant="destructive" className={TAP} disabled={busy} onClick={() => remove(removing)}>{busy ? "Removing" : "Remove rule"}</Button>
            </SheetFooter>
          </SheetContent>
        </Sheet>
      )}
    </Card>
  );
}

// The Spam Response workflow in n8n: follow up only (alerts, repeat sender checks, AI second opinion, weekly
// summaries). Blocking, screening and rate limits never wait for it. Switching it on or off is audited.
function Automation({ info, canSave, onSaved }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [limit, setLimit] = useState(info?.ai_monthly_limit ?? 200);
  const [confirmAi, setConfirmAi] = useState(false);
  const [reason, setReason] = useState("");
  if (!info?.available) {
    return <Card><CardContent className="tw:text-sm tw:text-muted-foreground">The spam automation queue isn&apos;t switched on for Zella Voice yet.</CardContent></Card>;
  }
  async function save(patch, message) {
    setBusy(true);
    setError("");
    try {
      await callOwnerFunction("spam_admin_automation_save", { automation: patch, reason: reason.trim() });
      setConfirmAi(false);
      setReason("");
      onSaved(message);
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }
  const closeConfirm = () => { if (busy) return; setConfirmAi(false); setError(""); setReason(""); };
  const q = info.queue ?? {};
  const row = "tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:py-3";
  return (
    <Card>
      <CardHeader>
        <CardTitle>Spam automation</CardTitle>
        <CardDescription>The Zella Voice Spam Response workflow, run by n8n, the automation workers, follows up on incidents the database has already found: alerts, repeat sender checks, an optional AI second opinion and weekly summaries. Blocking, screening and limits never wait for it. If it doesn&apos;t run within 15 minutes, high risk alerts are sent by the database instead.</CardDescription>
      </CardHeader>
      <CardContent className="tw:divide-y tw:divide-border">
        {error && !confirmAi && <p className="tw:m-0 tw:pb-3 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">{error}</p>}
        <div className={`${row} tw:first:pt-0`}>
          <div className="tw:min-w-0">
            <div className="tw:font-medium">Spam Response workflow</div>
            <div className="tw:text-sm tw:text-muted-foreground">{info.live ? "On: medium and high incidents are queued for it." : "Off: everything is handled in the database."}</div>
          </div>
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
            <StatusBadge tone={info.live ? "success" : "neutral"}>{info.live ? "On" : "Off"}</StatusBadge>
            {/* Turning it on is asked for and approved by a second person in AI and phone > Switches (owner decision,
                PR #182; sql/zella_live_switches.sql); spam_admin_automation_save refuses it here too. Off stays here. */}
            {canSave && (info.live
              ? <Button type="button" variant="outline" className={TAP} disabled={busy} onClick={() => save({ live: false }, "Spam Response switched off.")}>Switch off</Button>
              : <Button asChild variant="outline" className={TAP}>
                  <a href="/ai-phone/switches" onClick={(e) => { e.preventDefault(); navigate("/ai-phone/switches"); }}>Ask to switch on</a>
                </Button>)}
          </div>
          {canSave && !info.live && <p className="tw:m-0 tw:w-full tw:text-xs tw:text-muted-foreground">Turning this on needs a second person&apos;s approval. Ask for it in AI and phone &gt; Switches.</p>}
        </div>
        <div className={row}>
          <div className="tw:min-w-0">
            <div className="tw:font-medium">AI second opinion</div>
            <div className="tw:text-sm tw:text-muted-foreground">{info.ai_live ? "On, for businesses that opt in." : "Off."} Only medium risk texts and emails, details removed first; it never blocks anyone. Turning it on needs a reason.</div>
          </div>
          <div className="tw:flex tw:items-center tw:gap-2">
            <StatusBadge tone={info.ai_live ? "success" : "neutral"}>{info.ai_live ? "On" : "Off"}</StatusBadge>
            {canSave && <Button type="button" variant="outline" className={TAP} disabled={busy} onClick={() => (info.ai_live ? save({ ai_live: false }, "AI second opinion switched off.") : setConfirmAi(true))}>{info.ai_live ? "Switch off" : "Switch on"}</Button>}
          </div>
        </div>
        <div className={row}>
          <div className="tw:min-w-0">
            <div className="tw:font-medium">n8n, the automation workers</div>
            <div className="tw:text-sm tw:text-muted-foreground">{info.n8n_connected ? (info.last_run ? `Last called ${when(info.last_run)}, ${info.runs_total} runs in total.` : "Address set; not called yet.") : "No address set: the workflow can't be called."}</div>
          </div>
          <StatusBadge tone={info.n8n_connected ? (info.last_run ? "success" : "warning") : "danger"}>{info.n8n_connected ? (info.last_run ? "Connected" : "Waiting") : "Not connected"}</StatusBadge>
        </div>
        <div className="tw:grid tw:gap-2 tw:py-3 tw:sm:grid-cols-[minmax(0,1fr)_16rem] tw:sm:items-center">
          <Label htmlFor="sa-ai-limit" className="tw:font-normal">AI reviews per business per month</Label>
          <div className="tw:flex tw:items-center tw:gap-2">
            <Input id="sa-ai-limit" type="number" min={0} max={10000} value={limit} disabled={!canSave || busy} onChange={(e) => setLimit(e.target.value)} className={`${TAP} tw:w-24`} />
            {canSave && <Button type="button" variant="outline" className={TAP} disabled={busy || Number(limit) === Number(info.ai_monthly_limit)} onClick={() => save({ ai_monthly_limit: Number(limit) }, "AI review limit saved.")}>Save</Button>}
          </div>
        </div>
        <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:pt-3 tw:sm:grid-cols-3">
          {[["Waiting", q.pending], ["Running", q.processing], ["Done", q.done], ["Failed", q.failed], ["Sent by the database instead", q.fallback], ["AI reviewed", q.ai_reviewed]].map(([k, v]) => (
            <div key={k} className="tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3"><div className="tw:text-lg tw:font-semibold">{v ?? 0}</div><div className="tw:text-xs tw:text-muted-foreground">{k}</div></div>
          ))}
        </div>
      </CardContent>
      {confirmAi && (
        <Sheet open onOpenChange={(o) => !o && closeConfirm()}>
          <SheetContent side="right" className="tw:w-full tw:sm:max-w-md">
            <SheetHeader>
              <SheetTitle>Switch on AI second opinion?</SheetTitle>
              <SheetDescription>For businesses that opt in, medium risk texts and emails go to the AI provider with names, numbers and email addresses removed first. The answer is a suggestion for the team and never blocks anyone. Only a Zella Voice owner or a platform admin with full access can switch it on.</SheetDescription>
            </SheetHeader>
            <div className="tw:flex tw:flex-col tw:gap-3 tw:px-4">
              {error && <p className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">Not switched on: {error}</p>}
              <Field label="Reason" hint="At least 3 characters. Kept in the audit log." id="sa-ai-r">
                <Textarea id="sa-ai-r" rows={3} value={reason} maxLength={300} disabled={busy} onChange={(e) => setReason(e.target.value)} />
              </Field>
            </div>
            <SheetFooter className="tw:flex-row tw:justify-end">
              <Button type="button" variant="outline" className={TAP} data-safe onClick={closeConfirm} disabled={busy}>Go back</Button>
              <Button type="button" className={TAP} disabled={busy || reason.trim().length < 3} onClick={() => save({ ai_live: true }, "AI second opinion switched on.")}>{busy ? "Saving" : "Switch on"}</Button>
            </SheetFooter>
          </SheetContent>
        </Sheet>
      )}
    </Card>
  );
}
