// Operations, Automations (owner, 20 Dec 2026; was the Automations page's Automations, Runs, Failed runs and
// Templates tabs, same reads and rules; its Overview and Scheduler & n8n tabs are on Health now): every business's
// automations, what they ran and what failed. Pausing, resuming and retrying change the database only; a retry
// replays the stored event once, and only when nothing from the failed run happened yet. Templates are read only.
// Pause all and Resume all for one business, Retry and Mark as reviewed show only with integrations.manage, and the
// database checks again.
import { useCallback, useEffect, useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Icon } from "@/Icon";
import { navigate } from "../../router";
import { PERIODS, durationText, numText, rpc, since, useLoad, useOptions, words, whenText } from "../adminOps";
import { DataTable, ErrorNote, Facts, Filters, Muted, NotAvailable, Pager, Panel, Pill, ReasonDialog, Search, Select, Side, SubHead, Timeline } from "./kit.jsx";
import { AUTOMATION_VIEWS, PAGE, TAP, may, opsPath, vendorWords } from "./opsWords.js";

const tone = (s) => (s === "active" || s === "succeeded" ? "success" : s === "failed" ? "danger" : s === "paused" || s === "running" ? "warning" : "neutral");
const STATUS_LABEL = { disabled: "Archived" };
const statusWord = (s) => STATUS_LABEL[s] ?? words(s);

// a short note after a change, in place of the old toast
function useNote() {
  const [note, setNote] = useState(null);
  useEffect(() => { if (!note) return undefined; const t = setTimeout(() => setNote(null), 4500); return () => clearTimeout(t); }, [note]);
  const node = note && <Alert role="status"><Icon name="check_circle" size="sm" /><AlertDescription>{note}</AlertDescription></Alert>;
  return [node, setNote];
}

export default function AutomationsTab({ me, view, onOpenBusiness }) {
  const [note, say] = useNote();
  const options = useOptions();
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <nav aria-label="Automations views" className="tw:flex tw:flex-wrap tw:gap-2">
        {AUTOMATION_VIEWS.map(([k, label]) => (
          <Button key={k} type="button" size="sm" variant={view === k ? "secondary" : "ghost"} className={TAP} aria-current={view === k ? "page" : undefined}
            onClick={() => navigate(opsPath("automations", k))}>{label}</Button>
        ))}
      </nav>
      {note}
      <ErrorNote error={options.error} onRetry={options.reload} />
      {view === "directory" && <Directory me={me} options={options.data} say={say} onOpenBusiness={onOpenBusiness} />}
      {(view === "runs" || view === "failed") && <Runs key={view} failed={view === "failed"} me={me} options={options.data} say={say} onOpenBusiness={onOpenBusiness} />}
      {view === "templates" && <Templates />}
    </div>
  );
}

const businessLink = (id, name, onOpenBusiness) => <Button type="button" variant="link" className={`${TAP} tw:h-auto tw:p-0 tw:whitespace-normal`} onClick={() => onOpenBusiness(id)}>{name}</Button>;

function Directory({ me, options, say, onOpenBusiness }) {
  const [f, setF] = useState({ q: "", status: null, trigger: null, business: null, industry: null, offset: 0 });
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v, offset: 0 }));
  const setQ = useCallback((v) => setF((x) => ({ ...x, q: v, offset: 0 })), []);
  const list = useLoad(() => rpc("zella_admin_automations", { p_q: f.q || null, p_status: f.status, p_trigger: f.trigger, p_business: f.business, p_industry: f.industry, p_limit: PAGE, p_offset: f.offset }), [f]);
  const [open, setOpen] = useState(null);
  const [all, setAll] = useState(null);   // "pause" | "resume"
  const manage = may(me, "integrations.manage");
  const businessName = options?.businesses.find((b) => b.id === f.business)?.name;
  return (
    <Panel title="Automations" description="Automations are created from templates when a business is set up, and changed by the business in their app. There is no create automation here.">
      <Filters>
        <Search value={f.q} onChange={setQ} placeholder="Automation, business or trigger" />
        <Select label="Status" value={f.status} onChange={set("status")} options={[["active", "Active"], ["paused", "Paused"], ["disabled", "Archived"]]} />
        <Select label="Trigger" value={f.trigger} onChange={set("trigger")} options={(list.data?.triggers ?? []).map((t) => [t, words(t)])} />
        <Select label="Business" value={f.business} onChange={set("business")} options={(options?.businesses ?? []).map((b) => [b.id, b.name])} />
        <Select label="Industry" value={f.industry} onChange={set("industry")} options={(options?.industries ?? []).map((i) => [i.id, i.name])} />
        {manage && f.business && <Button type="button" variant="outline" className={`${TAP} tw:text-[var(--zella-danger)]`} onClick={() => setAll("pause")}>Pause all for this business</Button>}
        {manage && f.business && <Button type="button" variant="outline" className={TAP} onClick={() => setAll("resume")}>Resume all for this business</Button>}
      </Filters>
      {!manage && f.business && <Muted>Pausing every automation for a business needs the permission to manage integrations.</Muted>}
      <ErrorNote error={list.error} onRetry={list.reload} />
      <DataTable error={list.error} loading={list.loading} rows={list.data?.rows} onRow={(r) => setOpen(r.id)} empty="No automations match these filters."
        columns={[
          ["Automation", (r) => <span className="tw:font-medium">{r.name}</span>], ["Business", (r) => r.business_name], ["Industry", (r) => r.industry_name ?? "No industry"],
          ["Trigger", (r) => words(r.trigger_type)],
          ["Status", (r) => <span className="tw:flex tw:flex-wrap tw:gap-1"><Pill tone={tone(r.status)}>{statusWord(r.status)}</Pill>
            {!r.business_live && <Pill tone="neutral">Business not live</Pill>}{r.paused_by_suspension && <Pill tone="warning">Suspended</Pill>}</span>],
          ["Runs", (r) => numText(r.runs.total), "num"], ["Failed", (r) => (r.runs.failed ? <Pill tone="danger">{String(r.runs.failed)}</Pill> : "0"), "num"],
          ["Last run", (r) => whenText(r.runs.last_at, "Never")], ["Updated", (r) => whenText(r.updated_at, "Not recorded")],
        ]} />
      <Pager total={list.data?.total} offset={f.offset} onChange={(o) => setF((x) => ({ ...x, offset: o }))} />
      {open && <AutomationSheet id={open} onClose={() => setOpen(null)} onOpenBusiness={onOpenBusiness} onChanged={(m) => { say(m); list.reload(); }} />}
      {all === "pause" && (
        <ReasonDialog title={`Pause every automation for ${businessName}?`} danger confirmLabel="Pause all" onClose={() => setAll(null)}
          onConfirm={async (reason) => { const r = await rpc("zella_admin_business_automations_pause", { p_business_id: f.business, p_reason: reason }); say(`${r.paused} automation${r.paused === 1 ? "" : "s"} paused.`); list.reload(); }}>
          <p className="tw:m-0">Every active automation for this business stops sending reminders and follow ups. Nothing for other businesses changes. Resume all brings these back, except any that someone changes in the meantime; each one can also be resumed separately.</p>
        </ReasonDialog>
      )}
      {all === "resume" && (
        <ReasonDialog title={`Resume what Pause all paused for ${businessName}?`} confirmLabel="Resume all" onClose={() => setAll(null)}
          onConfirm={async (reason) => { const r = await rpc("zella_admin_business_automations_resume", { p_business_id: f.business, p_reason: reason }); say(r.resumed ? `${r.resumed} automation${r.resumed === 1 ? "" : "s"} resumed.` : "Nothing to resume: no automation is still paused by Pause all."); list.reload(); }}>
          <p className="tw:m-0">Only automations that Pause all paused, and that nobody has changed since, start again. Ones the business paused itself, ones paused before, and ones paused because the business is suspended stay paused.</p>
        </ReasonDialog>
      )}
    </Panel>
  );
}

const VERB = { active: ["Resume", "Resumed"], paused: ["Pause", "Paused"], disabled: ["Archive", "Archived"] };

function AutomationSheet({ id, onClose, onOpenBusiness, onChanged }) {
  const d = useLoad(() => rpc("zella_admin_automation_detail", { p_id: id }), [id]);
  const [change, setChange] = useState(null);
  const a = d.data?.automation;
  const queue = (q) => (q && Object.keys(q).length ? Object.entries(q).map(([k, v]) => `${words(k)}: ${v}`).join(", ") : "Nothing waiting");
  const settings = a ? Object.entries(a.trigger_config ?? {}).filter(([, v]) => typeof v !== "object") : [];
  return (
    <Side title={a?.name ?? "Automation"} description={a ? `${a.business_name}, ${words(a.trigger_type)}` : null} onClose={onClose}>
      <ErrorNote error={d.error} onRetry={d.reload} />
      {!a ? <Muted role="status">Loading</Muted> : (
        <>
          <Facts rows={[["Business", businessLink(a.business_id, a.business_name, onOpenBusiness)],
            ["Business live", a.business_live ? "Yes" : "No. Nothing runs until it goes live"], ["Trigger", words(a.trigger_type)],
            ["Status", <Pill key="s" tone={tone(a.status)}>{statusWord(a.status)}</Pill>], a.paused_by_suspension ? ["Paused because", "The business was suspended"] : null,
            ["Description", a.description], ["Created", whenText(a.created_at)], ["Updated", whenText(a.updated_at)]]} />
          {settings.length > 0 && <><SubHead>Settings</SubHead><Facts rows={settings.map(([k, v]) => [words(k), String(v)])} /></>}
          <SubHead>Queue for this business</SubHead>
          <Facts rows={[["Follow ups", queue(d.data.queue.followups)], d.data.queue.reminders !== null ? ["Reminders", queue(d.data.queue.reminders)] : null]} />
          <SubHead>Recent runs</SubHead>
          {d.data.runs.length
            ? <Timeline items={d.data.runs.map((r) => [r.id, <span key="h" className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><Pill tone={tone(r.status)}>{words(r.status)}</Pill>{whenText(r.created_at)}</span>, r.error ?? (r.completed_at ? `Finished ${whenText(r.completed_at)}` : "")])} />
            : <Muted>No runs recorded. Reminders and follow ups are sent from the queue above rather than as runs.</Muted>}
          <SubHead>Changes</SubHead>
          {d.data.history.length
            ? <Timeline items={d.data.history.map((h, i) => [i, words(h.action.replace(/^automation\./, "")), `${whenText(h.at)}${h.new?.reason ? `. Reason: ${h.new.reason}` : ""}`])} />
            : <Muted>No recorded changes.</Muted>}
          {d.data.can_manage ? (
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              {a.status !== "active" && <Button type="button" className={TAP} disabled={!a.business_live} title={a.business_live ? "" : "The business isn't live"} onClick={() => setChange("active")}>Resume</Button>}
              {a.status === "active" && <Button type="button" variant="outline" className={TAP} onClick={() => setChange("paused")}>Pause</Button>}
              {a.status !== "disabled" && <Button type="button" variant="destructive" className={TAP} onClick={() => setChange("disabled")}>Archive</Button>}
            </div>
          ) : <Muted>Your admin role can see automations but not change them.</Muted>}
        </>
      )}
      {change && (
        <ReasonDialog title={`${VERB[change][0]} ${a.name}?`} danger={change === "disabled"} confirmLabel={VERB[change][0]} onClose={() => setChange(null)}
          onConfirm={async (reason) => { await rpc("zella_admin_automation_set_status", { p_id: a.id, p_status: change, p_reason: reason }); d.reload(); onChanged(`${VERB[change][1]}.`); }}>
          <p className="tw:m-0">{change === "active" ? `${a.business_name}'s customers start getting these messages again (when sending is live).`
            : change === "paused" ? "It stops until resumed. Work already in the queue isn't sent while it's paused."
              : "It's switched off and kept for the record. It can be resumed later."}</p>
        </ReasonDialog>
      )}
    </Side>
  );
}

function Runs({ failed, me, options, say, onOpenBusiness }) {
  const [f, setF] = useState({ days: 30, status: failed ? "failed" : null, business: null, q: "", offset: 0 });
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v, offset: 0 }));
  const setQ = useCallback((v) => setF((x) => ({ ...x, q: v, offset: 0 })), []);
  const list = useLoad(() => rpc("zella_admin_runs", { p_status: f.status, p_business: f.business, p_q: f.q || null, p_from: since(f.days), p_to: null, p_limit: PAGE, p_offset: f.offset }), [f]);
  const [open, setOpen] = useState(null);
  return (
    <Panel title={failed ? "Failed runs" : "Runs"} description={failed ? "Runs that failed, newest first. Open one to retry it or mark it as reviewed." : "Every workflow run, newest first."}>
      <Filters>
        <Search value={f.q} onChange={setQ} placeholder="Workflow or error" />
        <Select label="Period" value={String(f.days)} any={null} onChange={(v) => set("days")(Number(v))} options={PERIODS.map(([d, l]) => [String(d), l])} />
        {!failed && <Select label="Status" value={f.status} onChange={set("status")} options={[["running", "Running"], ["succeeded", "Succeeded"], ["failed", "Failed"], ["cancelled", "Canceled"]]} />}
        <Select label="Business" value={f.business} onChange={set("business")} options={(options?.businesses ?? []).map((b) => [b.id, b.name])} />
      </Filters>
      <ErrorNote error={list.error} onRetry={list.reload} />
      <DataTable error={list.error} loading={list.loading} rows={list.data?.rows} rowKey={(r) => `${r.kind}-${r.id}`} onRow={setOpen}
        empty={failed ? "No failed runs in this period." : "No runs recorded in this period."}
        columns={[
          ["Started", (r) => whenText(r.started_at, "Not started")], ["Workflow", (r) => <span className="tw:font-medium">{r.name}</span>], ["Business", (r) => r.business_name ?? "Platform"],
          ["Status", (r) => <span className="tw:flex tw:flex-wrap tw:gap-1"><Pill tone={tone(r.status)}>{words(r.status)}</Pill>{r.needs_manual && <Pill tone="warning">Needs a person</Pill>}</span>],
          ["Time", (r) => durationText(r.duration_seconds, "Not recorded")], ["Tries", (r) => String(r.attempts ?? 0), "num"],
          ["Error", (r) => (r.error ? `${r.failed_step ? `${words(r.failed_step)}: ` : ""}${r.error}` : "No error")],
        ]} />
      <Pager total={list.data?.total} offset={f.offset} onChange={(o) => setF((x) => ({ ...x, offset: o }))} />
      {open && <RunSheet row={open} me={me} onClose={() => setOpen(null)} onOpenBusiness={onOpenBusiness} onChanged={(m) => { say(m); list.reload(); }} />}
    </Panel>
  );
}

function RunSheet({ row, me, onClose, onOpenBusiness, onChanged }) {
  const d = useLoad(() => rpc("zella_admin_run_detail", { p_kind: row.kind, p_id: row.id }), [row.kind, row.id]);
  const [action, setAction] = useState(null);
  const r = d.data?.run;
  const manage = may(me, "integrations.manage");
  const mayReview = r && row.kind === "workflow" && r.status === "failed" && (d.data.dead_letter?.status !== "resolved" || r.needs_manual);
  return (
    <Side title={r?.name ?? "Run"} description={r ? `${r.business_name ?? "Platform"}, ${words(r.status)}` : null} onClose={onClose}>
      <ErrorNote error={d.error} onRetry={d.reload} />
      {!r ? <Muted role="status">Loading</Muted> : (
        <>
          {/* the run's correlation id is left out: it is a raw id (owner, 20 Dec 2026) */}
          <Facts rows={[["Business", r.business_id ? businessLink(r.business_id, r.business_name, onOpenBusiness) : "Platform"],
            ["Status", <Pill key="s" tone={tone(r.status)}>{words(r.status)}</Pill>], r.version ? ["Workflow version", String(r.version)] : null,
            ["Started", whenText(r.started_at, "Not started")], ["Finished", whenText(r.finished_at, "Not finished")], ["Tries", String(r.attempts ?? 0)],
            r.current_step ? ["Step", words(String(r.current_step))] : null, r.error_category ? ["Error type", words(r.error_category)] : null, r.error ? ["Error", r.error] : null,
            r.next_run_at ? ["Next try", whenText(r.next_run_at)] : null, r.providers_called?.length ? ["Providers called", r.providers_called.map(vendorWords).join("; ")] : null]} />
          <SubHead>Steps</SubHead>
          {d.data.steps.length
            ? <Timeline items={d.data.steps.map((s, i) => [i, <span key="h" className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><Pill tone={tone(s.status === "done" || s.status === "ok" ? "succeeded" : s.status)}>{s.status ? words(s.status) : "No status"}</Pill>{s.name ? words(s.name) : `Step ${i + 1}`}</span>, [s.at && whenText(s.at), s.error].filter(Boolean).join(". ")])} />
            : <Muted>No steps recorded.</Muted>}
          <Muted>Step inputs and outputs aren't shown: they can hold customer details.</Muted>
          {d.data.event && <><SubHead>Started by</SubHead><Facts rows={[["Event", words(d.data.event.type)], ["From", vendorWords(d.data.event.source)], ["Event status", words(d.data.event.status)],
            ["Received", whenText(d.data.event.received_at)], ["Event tries", String(d.data.event.attempts ?? 0)], d.data.event.error ? ["Event error", d.data.event.error] : null]} /></>}
          {d.data.dead_letter && <Facts rows={[["Dead letter", `${words(d.data.dead_letter.status)}${d.data.dead_letter.reason ? `: ${d.data.dead_letter.reason}` : ""}`],
            d.data.dead_letter.resolved_at ? ["Reviewed", whenText(d.data.dead_letter.resolved_at)] : null]} />}
          <SubHead>Retry</SubHead>
          {d.data.retry.ok
            ? manage ? <Muted>The original event is replayed once; this run stays as it was.</Muted> : <Muted>An admin who manages integrations can retry it.</Muted>
            : <Muted>Can't retry: {d.data.retry.why}</Muted>}
          {manage && (d.data.retry.ok || mayReview) && (
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              {d.data.retry.ok && <Button type="button" className={TAP} onClick={() => setAction("retry")}>Retry</Button>}
              {mayReview && <Button type="button" variant="outline" className={TAP} onClick={() => setAction("review")}>Mark as reviewed</Button>}
            </div>
          )}
        </>
      )}
      {action === "retry" && (
        <ReasonDialog title="Retry this run?" confirmLabel="Retry" onClose={() => setAction(null)}
          onConfirm={async (reason) => { await rpc("zella_admin_run_retry", { p_kind: row.kind, p_id: row.id, p_reason: reason }); d.reload(); onChanged("The event is back in the queue and runs once more on the next dispatch."); }}>
          <p className="tw:m-0">No step of this run succeeded and no provider was called, so replaying its event can't repeat a message. It runs on the next dispatch (if the scheduler is on).</p>
        </ReasonDialog>
      )}
      {action === "review" && (
        <ReasonDialog title="Mark this failure as reviewed?" confirmLabel="Mark reviewed" onClose={() => setAction(null)}
          onConfirm={async (note) => { await rpc("zella_admin_run_reviewed", { p_kind: row.kind, p_id: row.id, p_note: note }); d.reload(); onChanged("Marked as reviewed."); }}>
          <p className="tw:m-0">Its dead letter is closed and it no longer counts as needing a person. The run itself isn't changed or rerun.</p>
        </ReasonDialog>
      )}
    </Side>
  );
}

function Templates() {
  const [f, setF] = useState({ q: "", industry: null });
  const setQ = useCallback((v) => setF((x) => ({ ...x, q: v })), []);
  const list = useLoad(() => rpc("zella_admin_automation_templates", { p_q: f.q || null, p_industry: f.industry }), [f]);
  const [open, setOpen] = useState(null);
  const [offset, setOffset] = useState(0);
  const rows = list.data?.rows;
  return (
    <Panel title="Templates" description="The automations each industry's businesses start with. A business gets its own copy at setup; changing a copy never changes the template.">
      <Filters>
        <Search value={f.q} onChange={(v) => { setOffset(0); setQ(v); }} placeholder="Name or description" />
        <Select label="Industry" value={f.industry} onChange={(v) => { setOffset(0); setF((x) => ({ ...x, industry: v })); }} options={(list.data?.industries ?? []).map((i) => [i, words(i)])} />
      </Filters>
      <ErrorNote error={list.error} onRetry={list.reload} />
      <DataTable error={list.error} loading={list.loading} rows={rows?.slice(offset, offset + PAGE)} rowKey={(t) => t.id ?? `${t.industry_key}-${t.name}`} onRow={setOpen} empty="No templates match."
        columns={[["Template", (t) => <span className="tw:font-medium">{t.name}</span>], ["Industry", (t) => words(t.industry_key)], ["Trigger", (t) => words(t.trigger_type)],
          ["Businesses using it", (t) => numText(t.in_use), "num"], ["Active", (t) => numText(t.active), "num"]]} />
      <Pager total={rows?.length} offset={offset} onChange={setOffset} />
      {open && (
        <Side title={open.name} description={words(open.industry_key)} onClose={() => setOpen(null)}>
          <Facts rows={[["Industry", words(open.industry_key)], ["Trigger", words(open.trigger_type)], ["Description", open.description],
            ["Businesses using it", numText(open.in_use)], ["Active copies", numText(open.active)],
            ...Object.entries(open.settings ?? {}).filter(([, v]) => typeof v !== "object").map(([k, v]) => [words(k), String(v)])]} />
          <NotAvailable title="Templates are edited in the repository">They're seeded from each industry's automation presets in the industry configuration. Changing one here wouldn't reach businesses that already have their copy, so editing isn't offered.</NotAvailable>
        </Side>
      )}
    </Panel>
  );
}
