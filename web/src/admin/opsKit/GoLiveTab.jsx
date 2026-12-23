// Operations, Go live (owner, 20 Dec 2026; was the go live checklist on Platform operations, UI-23): secrets, settings
// and live switches, one list per group, every item in plain words. The technical name behind each item (a secret,
// setting, job, vault or trigger name) appears only inside the folded "For the engineer" detail, and a secret only as
// set or not set: its value never leaves the server. Scheduled jobs are counted here and listed on Health (one source
// per item). Read only: nothing is switched on here.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Progress } from "@/components/ui/progress";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { navigate } from "../../router";
import { rpc, useLoad } from "../adminOps";
import { STATE_PILL, goLiveChecklist } from "../goLive";
import { ErrorNote, Muted, Panel, Pill } from "./kit.jsx";
import { TAP, opsPath, plainDetail, plainLabel, techName } from "./opsWords.js";

// a table that isn't applied yet reads as "not checked", not as an error
const optional = (p) => p.catch(() => null);
const isReady = (r) => r.state === "ready";
const count = (rows) => ({ ready: rows.filter(isReady).length, total: rows.length });
const pctOf = ({ ready, total }) => (total ? Math.round((ready / total) * 100) : 0);
// the words under an item: what it is, and any note
const detailOf = (r) => [plainDetail(r.detail), r.note].filter(Boolean).join(". ");

function Group({ g }) {
  const [showReady, setShowReady] = useState(false);
  const c = count(g.rows);
  const open = g.rows.filter((r) => !isReady(r));
  return (
    <details className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border" open={open.length > 0} aria-label={g.title}>
      <summary className={`${TAP} tw:flex tw:cursor-pointer tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:py-2`}>
        <span><b>{g.title}</b>, {c.ready} of {c.total} ready</span>
        <Progress value={pctOf(c)} className="tw:w-32" aria-hidden="true" />
      </summary>
      <div className="tw:flex tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:px-4 tw:py-3">
        {g.note && <Muted>{g.note}</Muted>}
        {(showReady ? g.rows : open).length > 0 ? (
          <ul className="tw:m-0 tw:list-none tw:p-0">
            {(showReady ? g.rows : open).map((r) => {
              const [tone, label] = STATE_PILL[r.state];
              return (
                <li key={r.key} data-go-live={r.key} data-go-live-state={r.state}
                  className="tw:flex tw:items-start tw:justify-between tw:gap-3 tw:border-b tw:border-border tw:py-2 tw:last:border-b-0">
                  <div className="tw:min-w-0"><div className="tw:font-medium">{plainLabel(r)}</div><div className="tw:text-sm tw:text-muted-foreground">{detailOf(r)}</div></div>
                  <Pill tone={tone}>{label}</Pill>
                </li>
              );
            })}
          </ul>
        ) : <Muted>Everything in this group is ready.</Muted>}
        <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-2">
          {c.ready > 0 && open.length > 0 && (
            <Button type="button" variant="ghost" size="sm" className={TAP} aria-expanded={showReady} onClick={() => setShowReady((v) => !v)}>
              {showReady ? `Hide ready (${c.ready})` : `Show ready (${c.ready})`}
            </Button>
          )}
          <details className="tw:text-sm" data-engineer>
            <summary className={`${TAP} tw:flex tw:cursor-pointer tw:items-center tw:text-muted-foreground`}>For the engineer</summary>
            <dl className="tw:m-0 tw:grid tw:gap-1">
              {g.rows.map((r) => { const t = techName(r.hint); return <div key={r.key} className="tw:grid tw:gap-0.5 tw:sm:grid-cols-[1fr_auto]"><dt className="tw:text-muted-foreground">{plainLabel(r)}</dt><dd className="tw:m-0">{t.kind} <code className="tw:break-all">{t.name}</code></dd></div>; })}
            </dl>
          </details>
        </div>
      </div>
    </details>
  );
}

export default function GoLiveTab({ refresh = 0 }) {
  const server = useLoad(() => callOwnerFunction("go_live_checklist"), [refresh]);
  const triggers = useLoad(() => optional(rpc("zella_admin_email_triggers")), [refresh]);
  const health = useLoad(() => rpc("zella_admin_scheduler_health"), [refresh]);
  const list = goLiveChecklist({ server: server.data, health: health.data, triggers: triggers.data });
  const shown = list.groups.filter((g) => g.key !== "jobs");
  const jobs = count(list.groups.find((g) => g.key === "jobs")?.rows ?? []);
  const all = count(shown.flatMap((g) => g.rows));
  return (
    <div id="go-live" data-go-live-ready={list.ready} data-go-live-total={list.total} className="tw:flex tw:flex-col tw:gap-4">
      <Panel title="Go live checklist"
        description={`${all.ready} of ${all.total} ready${list.unknown ? `, ${list.unknown} not checked` : ""}. Each channel has its own switch: texts, emails and calls reach customers only once that channel is switched on and its own items are ready. This list switches nothing on.`}>
        <ErrorNote error={server.error} onRetry={server.reload} />
        <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
          {shown.map((g) => { const c = count(g.rows); return (
            <div key={g.key} className="tw:flex tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3">
              <span className="tw:text-sm tw:text-muted-foreground">{g.title}</span>
              <span className="tw:text-xl tw:font-semibold">{c.ready} <small className="tw:text-sm tw:font-normal tw:text-muted-foreground">of {c.total} ready</small></span>
              <Progress value={pctOf(c)} aria-hidden="true" />
            </div>); })}
          <button type="button" onClick={() => navigate(`${opsPath("health")}#scheduled-jobs`)} aria-label={`Scheduled jobs, ${jobs.ready} of ${jobs.total} on. Open them on Health`}
            className={`${TAP} tw:flex tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-transparent tw:p-3 tw:text-left tw:hover:bg-muted`}>
            <span className="tw:flex tw:items-center tw:justify-between tw:text-sm tw:text-muted-foreground">Scheduled jobs <Icon name="chevron_right" size="sm" /></span>
            <span className="tw:text-xl tw:font-semibold">{jobs.ready} <small className="tw:text-sm tw:font-normal tw:text-muted-foreground">of {jobs.total} on</small></span>
            <Progress value={pctOf(jobs)} aria-hidden="true" />
          </button>
        </div>
        <div className="tw:flex tw:flex-col tw:gap-3">{shown.map((g) => <Group key={g.key} g={g} />)}</div>
      </Panel>
    </div>
  );
}
