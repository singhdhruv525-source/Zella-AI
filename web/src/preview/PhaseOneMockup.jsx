// Phase 1 mock-ups of the redesigned CRM (development only, never in a production build): the new menu and the Today
// page for one industry, at desktop or phone width. /app/mockup?industry=<slug>&view=desktop|phone. The menu comes from
// the real model (navGroups.js) and the phone tabs from the approved phone rule (phoneTabs.js); words from makeTerm.
import { Icon } from "../Icon";
import { makeTerm } from "../businessWorkspace";
import { buildGroupedNavigation } from "../navigation/navGroups";
import { buildNavigation } from "../navigation/navConfig";
import { MORE_TAB, crmTabs } from "../navigation/phoneTabs";
import { previewFor } from "./previewIndustries";
import { MOCK, WAITING, FOLLOW_UPS } from "./mockupData";
import { ChangeStrip } from "../ui/ChangeStrip";
import { EmptyState } from "../ui/EmptyState";
import { PageHeader } from "../ui/PageHeader";
import { StatusBadge } from "../ui/StatusBadge";
import { SummaryTile } from "../ui/SummaryTile";
import "./mockup.css";

function access(nav) {
  return { role: nav.role, modules: new Set(nav.modules.map((m) => m.slug)), recordTypes: [], configured: true,
    operationsLabel: nav.operations_label, capabilities: nav.capabilities };
}

function Sidebar({ workspace, groups }) {
  return (
    <nav className="mk-side" aria-label="Main menu">
      <div className="mk-brand">Zella Voice</div>
      <div className="mk-biz"><strong>{workspace.name}</strong><small>{workspace.industry}</small></div>
      {groups.map((g) => (
        <div key={g.id} className="mk-group">
          <p className="mk-group-label">{g.label}</p>
          <ul>{g.items.map((i) => (
            <li key={i.id}><a className={i.id === "today" ? "mk-item on" : "mk-item"} aria-current={i.id === "today" ? "page" : undefined}>
              <Icon name={i.icon} />{i.label}</a></li>
          ))}</ul>
        </div>
      ))}
    </nav>
  );
}

function Today({ m, term }) {
  return (
    <main className="mk-main">
      <PageHeader title="Today" description={m.date}
        actions={<><button type="button" className="ba-btn">Add {term("lead").toLowerCase()}</button>
          <button type="button" className="ba-btn primary">New {term("booking").toLowerCase()}</button></>} />
      <ChangeStrip items={m.changes} />
      <div className="zb-tiles">{m.tiles.map((t) => <SummaryTile key={t.label} {...t} loaded onOpen={() => {}} />)}</div>
      <div className="mk-cols">
        <section className="mk-panel">
          <h2>{m.listTitle}</h2>
          <ul className="mk-rows">{m.list.map((r) => (
            <li key={r.time + r.who}>
              <span className="mk-time">{r.time}</span>
              <span className="mk-who"><strong>{r.who}</strong><small>{[r.what, r.by].filter(Boolean).join(", ")}</small></span>
              <StatusBadge status={r.status} />
            </li>
          ))}</ul>
        </section>
        <div className="mk-stack">
          <section className="mk-panel">
            <h2>Waiting for a person <StatusBadge status="Live">{WAITING.length}</StatusBadge></h2>
            <ul className="mk-rows">{WAITING.map((w) => (
              <li key={w.who}><span className="mk-who"><strong>{w.who}</strong><small>{w.why}</small></span>
                <button type="button" className="ba-btn sm primary">Call back</button></li>
            ))}</ul>
          </section>
          <section className="mk-panel">
            <h2>Follow ups due</h2>
            <ul className="mk-rows">{FOLLOW_UPS.map((f) => (
              <li key={f.what}><span className="mk-who"><strong>{f.what}</strong><small>{f.due}</small></span><StatusBadge status={f.status} /></li>
            ))}</ul>
          </section>
          <section className="mk-panel">
            <h2>Spam protection</h2>
            <SummaryTile label="Calls blocked today" loaded={false} error onRetry={() => {}} icon="gpp_maybe" />
          </section>
        </div>
      </div>
      <section className="mk-panel">
        <h2>Building blocks in every state</h2>
        <div className="zb-tiles">
          <SummaryTile label="A figure" value={128} previous={97} loaded icon="insights" />
          <SummaryTile label="A true zero" value={0} loaded icon="insights" />
          <SummaryTile label="Didn't load" loaded={false} error onRetry={() => {}} icon="insights" />
          <SummaryTile label="Still loading" loaded={false} icon="insights" />
        </div>
        <p className="mk-badges">{["Live", "Confirmed", "Paused for payment", "Overdue", "Draft"].map((s) => <StatusBadge key={s} status={s} />)}</p>
        <EmptyState icon="event_available" title={`No ${term("bookings").toLowerCase()} today`}
          body={`New ${term("bookings").toLowerCase()} show here as Ava or your team books them.`}
          action={<button type="button" className="ba-btn primary">New {term("booking").toLowerCase()}</button>} />
      </section>
    </main>
  );
}

function PhoneBar({ tabs }) {
  return (
    <nav className="mk-tabs" aria-label="Tabs">
      {[...tabs, MORE_TAB].map((t, n) => (
        <a key={t.id ?? t.label} className={n === 0 ? "mk-tab on" : "mk-tab"}><Icon name={t.icon} /><span>{t.label}</span></a>
      ))}
    </nav>
  );
}

export default function PhaseOneMockup() {
  const q = new URLSearchParams(window.location.search);
  const slug = q.get("industry") ?? "dental";
  const phone = q.get("view") === "phone";
  // The look to check: zella (the default), classic or glass (Settings, Appearance).
  const look = q.get("theme") ?? "zella";
  if (look === "classic") delete document.documentElement.dataset.zellaTheme; else document.documentElement.dataset.zellaTheme = look;
  const { workspace, nav } = previewFor(slug);
  const term = makeTerm(workspace);
  const m = MOCK[nav.industry.slug];
  const groups = buildGroupedNavigation(access(nav), term);
  const tabs = crmTabs({ groups: buildNavigation(access(nav), term), capabilities: nav.capabilities, industry: nav.industry.slug });
  return (
    <div className={`ba-root mk ${phone ? "mk-phone" : "mk-desk"}`}>
      {phone ? (
        <>
          <header className="mk-top"><strong>{workspace.name}</strong><Icon name="search" /><Icon name="notifications" /></header>
          <Today m={m} term={term} />
          <PhoneBar tabs={tabs} />
        </>
      ) : (
        <><Sidebar workspace={workspace} groups={groups} /><Today m={m} term={term} /></>
      )}
    </div>
  );
}
