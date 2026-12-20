// One business's page, Overview tab, in the kit's User Profile layout (owner-approved mock-up
// web/src/dev/KitBusinessProfile.jsx; moved from BusinessDetails.jsx, BIZ-30). Two columns on a large screen, one on a
// phone. Before live the left column leads with what is left to go live; after live with how it is running and the plan.
// The right column has four stat cards, Recent calls (live only), Latest activity, Open alerts and Staff notes, then
// Phone numbers and Business size. Every fact is one business_detail already sent (the page shell passes it) or the
// Calls tab's own read (zella_admin_calls); nothing is made up, and a read that failed says so (UX-1).
import { useEffect, useId, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { friendlyError, rpc, useLoad } from "../admin/adminOps";
import { navigate } from "../router";
import { formatDateTime, formatTimeZone, setupDone as isSetupDone, timeAgo } from "../ownerFormat";
import { actionLabel } from "../copy/auditActions";
import { Button } from "@/components/ui/button";
import { Card as KitCard, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Progress } from "@/components/ui/progress";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";
import { formatPhone } from "../lib/format.js";
import { AlertsCard, GoLiveReadinessCard } from "./OverviewCards";
import { Details, H2, Section } from "./kit";
import NotesCard from "./NotesCard";
import { isSystemRecord, readyChecks } from "./sectionKit.js";
import { HEALTH_TONES, healthRows, planUsageView } from "./health.js";
import { recentCallRows, recentCallsArgs, recentCallsState } from "./recentCalls.js";
import { liveTiles, setupTiles } from "./vitals.js";


// Small, Medium or Large: set by a Zella Voice admin, never guessed from the industry. Offers can target it.
// Saved through the admin function (business_size_save: businesses.manage, two step checked, audited; BIZ-08, UI-05).
function BusinessSizeCard({ businessId, size, onSaved, canEdit }) {
  const fieldId = useId();
  const [value, setValue] = useState(size ?? "");
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  useEffect(() => setValue(size ?? ""), [size]);
  async function save() {
    setBusy(true);
    setNotice("");
    setError("");
    try {
      // expectedSize: the size this page showed, so a save from a stale page never overwrites someone else's
      const r = await callOwnerFunction("business_size_save", { businessId, size: value || null, expectedSize: size ?? null });
      setNotice(r?.changed === false ? "Nothing changed." : "Business size saved.");
      onSaved();
    } catch (err) {
      setError(/Unknown action/i.test(err?.message ?? "") ? "Business size wasn't saved. Changing it isn't switched on yet. Ask the Zella Voice team." : friendlyError(err));
    } finally {
      setBusy(false);
    }
  }
  return (
    <Section title="Business size" description="Used to decide which offers this business can get.">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-3">
        <div className="tw:flex tw:min-w-0 tw:flex-[1_1_180px] tw:flex-col tw:gap-2">
          <label htmlFor={fieldId} className="tw:text-sm tw:font-medium">Size</label>
          <select id={fieldId} value={value} onChange={(e) => setValue(e.target.value)} disabled={!canEdit || busy}
            className="tw:h-[var(--zella-tap-min)] tw:w-full tw:rounded-[var(--zella-radius-control)] tw:border tw:border-input tw:bg-background tw:px-3 tw:text-sm tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:disabled:opacity-50">
            <option value="">Not set</option>
            <option value="small">Small</option>
            <option value="medium">Medium</option>
            <option value="large">Large</option>
          </select>
        </div>
        {canEdit && (
          // outline: the page's one primary action is in the header (UX-7)
          <Button type="button" variant="outline" onClick={save} disabled={busy || value === (size ?? "")}>
            {busy ? "Saving…" : "Save size"}
          </Button>
        )}
      </div>
      {notice && <p role="status" className="tw:m-0 tw:mt-3 tw:text-sm tw:text-[var(--zella-success)]">{notice}</p>}
      {error && <p role="alert" className="tw:m-0 tw:mt-3 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
    </Section>
  );
}

// ---------------------------------------------------------------- left column

// the Ready list (owner-approved mock-up): the checks led by what a person does first, each worded as its step
// (sectionKit.js readyChecks), from the last done one before the first open check, six at most
function readyFirst(rows, max = 6) {
  const ordered = readyChecks(rows);
  const first = ordered.findIndex((r) => !r.ok);
  return ordered.slice(first === -1 ? 0 : Math.max(0, first - 1)).slice(0, max);
}

// Before live: what is left, from the server's go live checks (checksOf, the same reports as GoLiveReadinessCard).
// See all opens the full list in a dialog.
function ReadyCard({ data, checks }) {
  const [open, setOpen] = useState(false);
  // no checks at all is unknown, never "0 of 0 checks done" (UX-1)
  const rows = Array.isArray(checks?.rows) && checks.rows.length ? checks.rows : null;
  if (!rows) {
    return (
      <KitCard>
        <CardHeader><H2>Ready to go live</H2><CardDescription>Not available</CardDescription></CardHeader>
        <CardContent className="tw:text-sm tw:text-muted-foreground">The go live checks didn't load or aren't shown to you. Refresh the page to try again.</CardContent>
      </KitCard>
    );
  }
  const done = rows.filter((x) => x.ok).length;
  const pct = rows.length ? Math.round((100 * done) / rows.length) : 0;
  // partial: this role sees only some of the checks, so no percent or bar that would read as the whole
  const partial = checks.partial === true;
  return (
    <KitCard>
      <CardHeader>
        <H2 id="bd-ready-title">Ready to go live</H2>
        <CardDescription>{partial ? `${done} of the ${rows.length} checks shown to you are done` : `${done} of ${rows.length} checks done`}</CardDescription>
        {!partial && <CardAction className="tw:font-semibold tw:tabular-nums" aria-hidden="true">{pct}%</CardAction>}
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {!partial && <Progress value={pct} aria-labelledby="bd-ready-title" aria-valuetext={`${done} of ${rows.length} checks done`} />}
        {partial && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Some go live checks aren't shown to you, so this isn't the full list.</p>}
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">
          {readyFirst(rows).map((c) => (
            <li key={c.key} className="tw:flex tw:items-start tw:gap-2">
              <Icon name={c.ok ? "check_circle" : "radio_button_unchecked"} size="sm" className={cn("tw:mt-0.5", c.ok ? "tw:text-[var(--zella-success)]" : "tw:text-muted-foreground")} />
              <span className={c.ok ? "tw:text-muted-foreground tw:line-through" : "tw:text-foreground"}>
                <span className="tw:sr-only">{c.ok ? (c.notNeeded ? "Not needed: " : "Done: ") : "To do: "}</span>{c.title}
              </span>
            </li>
          ))}
        </ul>
        {/* the dialog's own trigger, so closing it puts focus back on this button (UX-17) */}
        <Dialog open={open} onOpenChange={setOpen}>
          <DialogTrigger asChild>
            <Button type="button" variant="outline" className="tw:self-start">{partial ? `See the ${rows.length} checks shown` : `See all ${rows.length} checks`}</Button>
          </DialogTrigger>
          <DialogContent className="tw:max-h-[90vh] tw:overflow-y-auto tw:sm:max-w-3xl">
            <DialogTitle className="tw:sr-only">Go live readiness</DialogTitle>
            <DialogDescription className="tw:sr-only">{partial ? "Only the go live checks shown to you, as the server reported them. Some aren't shown to you." : "Every go live check for this business, as the server reported it."}</DialogDescription>
            <GoLiveReadinessCard readiness={data.readiness} activation={data.activation} />
          </DialogContent>
        </Dialog>
      </CardContent>
    </KitCard>
  );
}

const TONE_ICON = {
  ok: "tw:text-[var(--zella-success)]", warning: "tw:text-[var(--zella-warning)]", danger: "tw:text-[var(--zella-danger)]",
  neutral: "tw:text-muted-foreground", unknown: "tw:text-muted-foreground",
};

// After live: one row per fact, each with an icon and words (health.js)
// a suspended or canceled business runs nothing now: its facts are said as from before (CodeAnt on #804, UX-1)
const STOPPED = {
  suspended: "Suspended: the AI receptionist, automations and workspace are stopped. What follows is from before.",
  cancelled: "Canceled: nothing runs for this business now. What follows is from before.",
};

function HealthCard({ data, phase }) {
  const stopped = STOPPED[phase] ?? null;
  return (
    <KitCard>
      <CardHeader>
        <H2>{stopped ? "How it was running" : "How it's running"}</H2>
        <CardDescription>{data.readAt ? <>Checked <time dateTime={new Date(data.readAt).toISOString()} title={formatDateTime(data.readAt)}>{timeAgo(data.readAt).toLowerCase()}</time></> : "From this page's last load"}</CardDescription>
      </CardHeader>
      <CardContent>
        {stopped && <p className="tw:m-0 tw:mb-3 tw:text-sm tw:text-foreground" role="note">{stopped}</p>}
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
          {healthRows(data).map((h) => (
            <li key={h.key} className="tw:flex tw:items-start tw:gap-2" data-tone={h.tone}>
              <Icon name={HEALTH_TONES[h.tone].icon} size="sm" className={cn("tw:mt-0.5", TONE_ICON[h.tone])} />
              <span className="tw:min-w-0">
                <span className="tw:block tw:font-medium tw:text-foreground"><span className="tw:sr-only">{HEALTH_TONES[h.tone].word}: </span>{h.title}</span>
                <span className="tw:text-sm tw:text-muted-foreground">{h.text}</span>
              </span>
            </li>
          ))}
        </ul>
      </CardContent>
    </KitCard>
  );
}

function PlanUsageCard({ data, onBilling }) {
  const { plan, usage } = planUsageView(data);
  return (
    <KitCard>
      <CardHeader>
        <H2>Plan and usage</H2>
        <CardDescription>{plan.title}{plan.detail ? `. ${plan.detail}` : ""}</CardDescription>
        <CardAction><Button type="button" variant="outline" size="sm" onClick={onBilling}>Billing</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        {usage.period && <p className="tw:m-0 tw:text-muted-foreground">This period {usage.period}.</p>}
        {usage.state === "ready" ? usage.rows.map((u) => (
          <div key={u.key} className="tw:flex tw:flex-col tw:gap-1.5">
            <div className="tw:flex tw:justify-between tw:gap-2"><span>{u.label}</span><span className="tw:tabular-nums">{u.text}</span></div>
            {u.percent !== null && <Progress value={u.percent} aria-label={`${u.label} used`} aria-valuetext={u.text} />}
          </div>
        )) : <p className="tw:m-0 tw:text-muted-foreground">{usage.state === "unknown" ? `Usage: ${usage.text}` : usage.text}</p>}
      </CardContent>
    </KitCard>
  );
}

function BusinessInfoCard({ data, b, address, edit, canManage, isCancelled, onOpenSetup }) {
  const items = [
    ["Legal name", b.legal_name], ["Industry", data.industryName], ["Time zone", formatTimeZone(b.timezone)], ["Business email", b.email],
    ["Business phone", b.phone ? formatPhone(b.phone) || b.phone : ""], ["Website", b.website], ["Address", address],
  ];
  // once setup is finished, the page's Edit (a live business confirms first); before, the business step itself
  const action = edit("business", "Edit", true) ?? (canManage && !isCancelled && !b?.suspended_at && !isSetupDone(b.onboarding_status)
    ? <Button type="button" variant="outline" size="sm" onClick={() => onOpenSetup(b.id, "business")}>Edit</Button> : null);
  return (
    <KitCard>
      <CardHeader>
        <H2>Business information</H2>
        {action && <CardAction>{action}</CardAction>}
      </CardHeader>
      <CardContent>
        <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
          {items.map(([k, v]) => (
            <div key={k} className="tw:contents">
              <dt className="tw:text-muted-foreground">{k}</dt>
              <dd className={cn("tw:m-0 tw:min-w-0 tw:[overflow-wrap:anywhere]", !v && "tw:text-muted-foreground")}>{v || "Not set"}</dd>
            </div>
          ))}
        </dl>
      </CardContent>
    </KitCard>
  );
}

const DOCS = [["business_registration", "Business registration"], ["owner_identity", "Owner's photo ID"]];
function docState(doc) {
  if (!doc) return ["danger", "Not uploaded"];
  if (doc.status === "verified") return ["success", "Verified"];
  if (doc.status === "rejected") return ["danger", `Rejected: ${doc.review_note ?? "no reason given"}`];
  return ["info", "Waiting for review"];
}
function VerificationCard({ data, b, businessId, canManage, isCancelled, onOpenSetup }) {
  // BIZ-06: setup can't be finished while suspended (the server refuses), so Upload, which opens setup, isn't offered
  const blocked = Boolean(b?.suspended_at) && !isSetupDone(b?.onboarding_status);
  return (
    <KitCard>
      <CardHeader>
        <H2>Verification</H2>
        <CardDescription>The business's registration and the owner's photo ID.</CardDescription>
        {/* with no document storage the wizard can't take an upload, so it isn't offered (the card says why) */}
        {canManage && !isCancelled && data.documentsAvailable !== false && (
          <CardAction>
            {data.documents?.length
              // BIZ-31: Review opens the verification queue for this business, while something is left to review;
              // Upload keeps the wizard's step
              ? (data.documents.every((d) => d.status === "verified") && data.documents.length >= DOCS.length ? null : <Button type="button" variant="outline" size="sm" onClick={() => navigate(`/verification?business=${businessId}`)}>Review</Button>)
              : blocked ? null : <Button type="button" variant="outline" size="sm" onClick={() => onOpenSetup(businessId, "owner")}>Upload</Button>}
          </CardAction>
        )}
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        {data.documentsAvailable === false ? (
          <p className="tw:m-0 tw:text-muted-foreground">Document storage isn't set up yet. Ask the Zella Voice team to finish it.</p>
        ) : DOCS.map(([kind, label]) => {
          const [tone, word] = docState((data.documents ?? []).find((d) => d.kind === kind));
          return (
            <div key={kind} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
              <span>{label}</span><StatusBadge tone={tone} className="tw:whitespace-normal">{word}</StatusBadge>
            </div>
          );
        })}
      </CardContent>
    </KitCard>
  );
}

// ---------------------------------------------------------------- right column

// four small stat cards (vitals.js): a value that wasn't sent says Not available, never 0
function StatCards({ tiles }) {
  return (
    <ul className="tw:m-0 tw:grid tw:list-none tw:grid-cols-2 tw:gap-3 tw:p-0 tw:md:grid-cols-4" aria-label="At a glance">
      {tiles.map((t) => (
        <li key={t.label} className="tw:flex tw:min-w-0 tw:flex-col tw:gap-1 tw:rounded-xl tw:border tw:bg-card tw:px-4 tw:py-3 tw:shadow-[var(--zella-shadow-md)]">
          <span className="tw:text-sm tw:text-muted-foreground">{t.label}</span>
          <strong className="tw:truncate tw:text-lg tw:font-semibold tw:tabular-nums tw:text-foreground" title={t.value}>{t.value}</strong>
          {t.note && (
            // a plain grey line, as the mock-up; a note that needs action still says so to screen readers
            <span className="tw:text-xs tw:text-muted-foreground">
              {t.tone === "warning" && <span className="tw:sr-only">Needs action: </span>}{t.note}
            </span>
          )}
        </li>
      ))}
    </ul>
  );
}

// The newest five calls from the Calls tab's read (zella_admin_calls): time, what happened and length, never a caller's
// number. Loading, empty and a failed read each look different (UX-1).
function RecentCallsCard({ businessId, onAll, reloadWith }) {
  // reloadWith: the page's business_detail answer; each reload of the page (Refresh included) reads the calls again
  const read = useLoad(() => rpc("zella_admin_calls", recentCallsArgs(businessId)), [businessId, reloadWith]);
  const state = recentCallsState(read);
  const tz = reloadWith?.business?.timezone ?? "America/New_York";
  const rows = state === "ready" ? recentCallRows(read.data.rows, tz) : [];
  return (
    <KitCard className="tw:gap-0 tw:pb-0">
      <CardHeader className="tw:pb-4">
        <H2>Recent calls</H2>
        <CardAction><Button type="button" variant="outline" size="sm" onClick={onAll}>All calls</Button></CardAction>
      </CardHeader>
      {state === "loading" && <div className="tw:px-6 tw:pb-4"><StateView state="loading" rows={3} /></div>}
      {state === "error" && (
        <div className="tw:pb-4"><StateView state="error" title="Recent calls didn't load" detail="Nothing was changed. Try again, or open the Calls tab." onRetry={read.reload} retrying={read.loading} /></div>
      )}
      {state === "empty" && (
        <div className="tw:pb-4"><StateView state="empty" title="No calls yet" detail="Calls show here once the phone number and AI receptionist are connected and callers ring." /></div>
      )}
      {state === "ready" && (
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="tw:ps-6">When</TableHead><TableHead>What happened</TableHead><TableHead className="tw:pe-6 tw:text-end">Length</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {rows.map((c) => (
              <TableRow key={c.id}>
                <TableCell className="tw:ps-6 tw:text-muted-foreground">{c.whenIso ? <time dateTime={c.whenIso}>{c.when}</time> : c.when}</TableCell>
                <TableCell>{c.what}</TableCell>
                <TableCell className="tw:pe-6 tw:text-end tw:tabular-nums">{c.length}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      )}
    </KitCard>
  );
}

const LATEST = 3;
// the newest few rows of what the Activity tab lists (audit.view only; the server leaves the list empty otherwise). The
// database's own "(system record)" rows repeat a person's change beside them, so they wait on the Activity tab.
function ActivityCard({ rows, onAll }) {
  const all = Array.isArray(rows) ? rows : [];
  const list = all.filter((log) => !isSystemRecord(log)).slice(0, LATEST);
  return (
    <KitCard>
      <CardHeader>
        <H2>Latest activity</H2>
        <CardAction><Button type="button" variant="outline" size="sm" onClick={onAll}>All activity</Button></CardAction>
      </CardHeader>
      <CardContent>
        {list.length ? (
          <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:border-s tw:p-0 tw:ps-5">
            {list.map((log) => (
              <li key={log.id} className="tw:relative">
                <span className="tw:absolute tw:-start-[25px] tw:top-1.5 tw:size-2.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-border-strong)]" aria-hidden="true" />
                <div className="tw:font-medium tw:text-foreground">{actionLabel(log.action, log.entity_type)}</div>
                <div className="tw:text-sm tw:break-words tw:text-muted-foreground">
                  {log.actor ?? (log.user_id ? "Someone not shown here" : "Zella Voice system")},{" "}
                  <time dateTime={log.created_at} title={formatDateTime(log.created_at)}>{timeAgo(log.created_at).toLowerCase()}</time>
                </div>
              </li>
            ))}
          </ol>
        ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{all.length ? "The latest records are all automatic system records. All activity lists them." : "No activity recorded yet."}</p>}
      </CardContent>
    </KitCard>
  );
}

export default function OverviewTab({ data, b, isCancelled, onOpenSetup, businessId, load, address, canManage, edit, setTab, checks, phase, activityShown }) {
  // after live (marked live by the server, also while suspended or canceled): how it runs; before: what is left
  const live = b.onboarding_status === "active";
  // the stat cards' last 30 days: calls and how many the AI answered, from the calls themselves (up to 100 rows; more
  // than that says Not available, vitals.js). Only after live; each reload of the page reads them again.
  const calls30 = useLoad(() => (live ? rpc("zella_admin_calls", { p_from: new Date(Date.now() - 30 * 864e5).toISOString(), p_to: null, p_business: businessId,
    p_direction: null, p_status: null, p_outcome: null, p_failed_only: false, p_q: null, p_limit: 100, p_offset: 0 }) : Promise.resolve(null)), [businessId, live, data]);
  return (
    <div className="bd-overview tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]" data-layout={live ? "live" : "setup"} data-phase={phase}>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        {live ? <><HealthCard data={data} phase={phase} /><PlanUsageCard data={data} onBilling={() => setTab("billing")} /></> : <ReadyCard data={data} checks={checks} />}
        <BusinessInfoCard data={data} b={b} address={address} edit={edit} canManage={canManage} isCancelled={isCancelled} onOpenSetup={onOpenSetup} />
        <VerificationCard data={data} b={b} businessId={businessId} canManage={canManage} isCancelled={isCancelled} onOpenSetup={onOpenSetup} />
      </div>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        <StatCards tiles={live ? liveTiles(data, calls30) : setupTiles(data)} />
        {live && <RecentCallsCard businessId={businessId} reloadWith={data} onAll={() => setTab("calls")} />}
        {activityShown && <ActivityCard rows={data.activity} onAll={() => setTab("activity")} />}
        <div className="tw:grid tw:items-start tw:gap-4 tw:xl:grid-cols-2 tw:[&>*]:min-w-0">
          <AlertsCard alerts={data.alerts} />
          <NotesCard businessId={businessId} reloadWith={data} />
        </div>
        {/* the business's numbers are in the header and on Phone and integrations; its size is an admin setting, kept in
            Details (owner-approved density, compare/differences.md 13 Dec 2026) */}
        <Details title="Details" note="Business size">
          <BusinessSizeCard businessId={businessId} size={b.business_size} onSaved={load} canEdit={canManage} />
        </Details>
      </div>
    </div>
  );
}
