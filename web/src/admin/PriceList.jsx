// The Plans area's "Price list" tab (UX and content brief and dashboard review, 2 Dec 2026; top tabs, owner decision MA6).
// The top tabs shell: the chosen plan fills the header band in its tint, with the plan picker (a radiogroup with arrow
// keys, like the Plans and Verification desks) where the actions go; the sections are the grouped tabs; one plan's facts
// below at the full width as a label and value list.
// "All plans" shows one table per section, its header and first column held in place while it scrolls in its box.
// Read only: only the owner sets prices (BIL-1), so there is no primary button. Every amount is from integer minor
// units through lib/money.js; the words and rules are in admin/priceList.js. It reads pricing_catalog (billing.view;
// docs/admin/PRICING_BUILD.md section 7); a server without it says so. A section can be linked by #hash.
import { useCallback, useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Icon } from "../BusinessUI";
import { Pill } from "../OwnerOverview";
import { isUnknownAction } from "../businessList.js";
import { useMedia } from "./spaces/media.js";
import { chipMove } from "./plans.js";
import TopTabs from "../ui/TopTabs";
import { PlanArt } from "./PlansHome";
import { ALL, NOT_BUILT, PRICE_RAIL, allPlans, planChips, planFacts, planIdentity, railHints, readPriceList, sectionFromHash, sectionHead } from "./priceList.js";
import { viewerZone } from "../lib/time";

const RAIL_WIDE = "(min-width: 900px)";
const clock = (d) => d.toLocaleTimeString("en-US", { timeZone: viewerZone(), hour: "numeric", minute: "2-digit" });
const readHash = () => { try { return sectionFromHash(window.location.hash); } catch { return "summary"; } };

function Value({ r }) {
  if (r.muted) return <span className="empty-value">{r.value ?? r.text}</span>;
  if (r.included) return <span className="pr-included"><Icon name="check" size="sm" />{r.value ?? r.text}</span>;
  return <>{r.value ?? r.text}</>;
}
function NotBuilt() {
  return <span className="pr-pill"><Pill tone="neutral">{NOT_BUILT}<span className="pp-sr-only">: Zella Voice doesn't enforce this limit yet</span></Pill></span>;
}
function Popular() {
  return <span className="pr-pill"><Pill tone="info">Popular</Pill></span>;
}

// One plan's rows as a label and value list (the ao-facts pattern)
function FactList({ rows }) {
  return (
    <dl className="ao-facts pr-facts">
      {rows.map((r) => (
        <div key={r.key} className={r.money ? "is-money" : ""}>
          <dt>{r.label}{r.popular && <Popular />}{r.note && <small className="pr-note">{r.note}</small>}</dt>
          <dd><Value r={r} />{r.notBuilt && <NotBuilt />}</dd>
        </div>
      ))}
    </dl>
  );
}

export default function PriceList() {
  const [state, setState] = useState({ loading: true });
  const [loadedAt, setLoadedAt] = useState(null);
  const request = useRef(0);
  const load = useCallback(async () => {
    const mine = ++request.current;
    setState((s) => ({ ...s, loading: true }));
    try {
      let catalog = null;
      try {
        catalog = readPriceList(await callOwnerFunction("pricing_catalog"));
      } catch (e) {
        if (!isUnknownAction(e)) throw e;
      }
      if (mine !== request.current) return;
      setState(catalog ? { catalog } : { unavailable: true });
      setLoadedAt(new Date());
    } catch {
      if (mine === request.current) setState((s) => ({ catalog: s.catalog, failed: true }));
    }
  }, []);
  useEffect(() => { Promise.resolve().then(load); }, [load]);

  const { catalog, loading, failed, unavailable } = state;
  const refresh = { label: "Refresh", detail: "Loads the price list again.", run: load };
  if (!catalog) {
    return (
      <div className="pr-page">
        <TopTabs tint="calm" titleTag="h2" label="Price list" mark={<PlanArt tier="all" />} eyebrow={<HeadPills />} title="Price list"
          actions={[{ key: "refresh", fold: "phone", menu: loading ? null : refresh,
            node: <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}><Icon name="refresh" size="sm" />{loading ? "Loading…" : "Refresh"}</button> }]} />
        {loading ? <div className="owner-empty-state op-gap" role="status" aria-busy="true"><strong>Loading the price list…</strong></div>
          : unavailable ? (
            <div className="owner-empty-state op-gap" role="status">
              <strong>The price list isn't on this server yet</strong>
              <p>It shows here once the price catalog is installed on this server. Nothing was changed.</p>
            </div>
          ) : (
            <div className="owner-empty-state op-gap" role="alert">
              <strong>The price list didn't load</strong>
              <p>Nothing was changed. Try again.</p>
              <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>Try again</button>
            </div>
          )}
      </div>
    );
  }
  const refreshNode = (
    <span className="pr-refresh">
      {loadedAt && <span className="pp-updated">{failed ? "Last updated" : "Updated"} {clock(loadedAt)}</span>}
      <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}><Icon name="refresh" size="sm" />{loading ? "Loading…" : "Refresh"}</button>
    </span>
  );
  return (
    <div className="pr-page">
      <Browser catalog={catalog} refresh={{ key: "refresh", fold: "phone", menu: loading ? null : refresh, node: refreshNode }}
        warning={failed && (
          <div className="ic-warning op-gap" role="status">
            <span>The latest refresh failed. Showing the price list loaded at {clock(loadedAt)}. It may be out of date.</span>
            <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>Try again</button>
          </div>
        )} />
    </div>
  );
}

// The price list's version and its two facts, read only and US dollars, in the header's eyebrow
function HeadPills({ version }) {
  return (
    <span className="pr-head-pills">
      <span>Price list{version ? ` ${version}` : ""}</span>
      <span title="Only the Zella Voice owner sets prices."><Pill tone="neutral">Read only<span className="pp-sr-only">. Only the Zella Voice owner sets prices.</span></Pill></span>
      <Pill tone="neutral">US dollars</Pill>
    </span>
  );
}

const tierTint = (t) => (t === ALL ? "calm" : ["core", "nova", "apex"].includes(t) ? t : "cust");

function Browser({ catalog, refresh, warning }) {
  const wide = useMedia(RAIL_WIDE);
  const [plan, setPlan] = useState("core");
  const [section, setSectionState] = useState(readHash);
  const titleRef = useRef(null);
  const focusTitle = useRef(false);
  useEffect(() => { if (focusTitle.current) { focusTitle.current = false; titleRef.current?.focus(); } });
  const setSection = (k, { focus = false } = {}) => {
    setSectionState(k);
    try { window.history.replaceState(window.history.state, "", `${window.location.pathname}${window.location.search}#${k}`); } catch { /* the link is a convenience */ }
    // on a phone the content is below the tab row: move to the section's title
    if (focus && !wide) focusTitle.current = true;
  };
  const chips = planChips(catalog);
  const chipKeys = (e) => {
    const to = chipMove(Math.max(0, chips.findIndex((c) => c.key === plan)), chips.length, e.key);
    if (to === null) return;
    e.preventDefault();
    setPlan(chips[to].key);
    e.currentTarget.querySelectorAll('[role="radio"]')[to]?.focus();
  };
  const hints = railHints(catalog, plan);
  const id = planIdentity(catalog, plan);
  const { title, note } = sectionHead(catalog, plan, section);
  const all = plan === ALL;
  const picker = (
    <div className="sp-stages pd-chips pr-chips" role="radiogroup" aria-label="Plan" onKeyDown={chipKeys}>
      {chips.map((c) => (
        <button key={c.key} type="button" role="radio" aria-checked={plan === c.key} aria-label={c.aria} tabIndex={plan === c.key ? 0 : -1}
          className={`sp-stage pd-chip${plan === c.key ? " is-on" : ""}`} onClick={() => setPlan(c.key)}>
          <span>{c.name}</span>{c.price && <b>{c.price}</b>}
        </button>
      ))}
    </div>
  );
  return (
    <>
      {/* the plan in the header band, the picker where the actions go, the sections as grouped tabs (owner decision MA6) */}
      <TopTabs tint={tierTint(plan)} titleTag="h2" label="Price list" mark={<PlanArt tier={all ? "all" : plan} />}
        eyebrow={<HeadPills version={catalog.catalog_version} />} title={id.name} line={id.lines.join(". ")}
        actions={[{ key: "plan", node: picker }, refresh]}
        tabs={{
          label: "Price list sections", idPrefix: "pr", current: section, controls: () => "pr-panel",
          onSelect: (k, how) => setSection(k, { focus: !how?.keyboard }),
          groups: PRICE_RAIL.map((g) => ({
            key: g.key, label: g.label,
            tabs: g.sections.map(([k, label]) => ({ key: k, label, hint: hints[k], quiet: /^\d+$/.test(hints[k] ?? "") })),
          })),
        }} />
      {warning}
      <section className="owner-panel pr-main" id="pr-panel" role="tabpanel" aria-labelledby={`pr-tab-${section}`}>
        <h2 tabIndex={-1} ref={titleRef}>{title}</h2>
        {note && <p className="op-muted pr-lead">{note}</p>}
        {all ? <AllPlans catalog={catalog} section={section} onPick={setPlan} /> : <OnePlan catalog={catalog} tier={plan} section={section} name={id.name} />}
      </section>
    </>
  );
}

function Empty({ name, section }) {
  return (
    <div className="owner-empty-state"><strong>Nothing in this section for {name}</strong><p>The price list has no {section.toLowerCase()} for this plan.</p></div>
  );
}

function OnePlan({ catalog, tier, section, name }) {
  const rows = planFacts(catalog, tier, section);
  const label = sectionHead(catalog, tier, section).title;
  if (!rows.length) return <Empty name={name} section={label} />;
  if (section === "limits") {
    const built = rows.filter((r) => !r.notBuilt), later = rows.filter((r) => r.notBuilt);
    return (
      <>
        <FactList rows={built} />
        {later.length > 0 && (
          <details className="pr-fold">
            <summary>{NOT_BUILT} ({later.length})<span className="op-muted">On the price list, not enforced yet</span></summary>
            <FactList rows={later} />
          </details>
        )}
      </>
    );
  }
  if (section === "automation_packs") return <PackList rows={rows} />;
  return <FactList rows={rows} />;
}

// Each pack opens to show its automations; this plan's answer sits on the pack
function PackList({ rows }) {
  return (
    <ul className="pr-packs" role="list">
      {rows.map((p) => (
        <li key={p.key}>
          <details className="pr-pack">
            <summary aria-label={`${p.label}, ${p.count} automations, ${p.value}`}>
              <span className="pr-pack-name">{p.label} <span className="op-muted">({p.count})</span></span>
              <Value r={p} />
            </summary>
            {p.note && <p className="pr-note">{p.note}</p>}
            {p.automations.length ? <ul className="pr-pack-list">{p.automations.map((n) => <li key={n}>{n}</li>)}</ul>
              : <p className="pr-note">No automations listed for this pack yet.</p>}
          </details>
        </li>
      ))}
    </ul>
  );
}

function AllPlans({ catalog, section, onPick }) {
  if (section === "summary") {
    const { cards } = allPlans(catalog, "summary");
    return (
      <ul className="pr-cards" role="list">
        {cards.map((c) => (
          <li key={c.key} className="pr-card">
            <div className="pr-card-head"><h3>{c.name}</h3>{c.tag && <Pill tone="neutral">{c.tag}</Pill>}</div>
            <FactList rows={c.rows} />
            <button type="button" className="owner-secondary-button pr-see" onClick={() => onPick(c.key)}>See {c.name}</button>
          </li>
        ))}
      </ul>
    );
  }
  const t = allPlans(catalog, section);
  const label = sectionHead(catalog, ALL, section).title;
  if (!t.rows.length) return <div className="owner-empty-state"><strong>No add ons in this group yet</strong><p>They show here once they're on the price list.</p></div>;
  if (section === "limits") {
    const built = t.rows.filter((r) => !r.notBuilt), later = t.rows.filter((r) => r.notBuilt);
    return (
      <>
        <Table t={{ ...t, rows: built }} label={`${label} for every plan`} />
        {later.length > 0 && (
          <details className="pr-fold">
            <summary>{NOT_BUILT} ({later.length})<span className="op-muted">On the price list, not enforced yet</span></summary>
            <Table t={{ ...t, rows: later }} label={`${label} not built yet, for every plan`} />
          </details>
        )}
      </>
    );
  }
  return <Table t={t} label={`${label} for every plan`} />;
}

// One table: the header and the first column stay in place while it scrolls in its own box (UX-21). Money right aligned.
function Table({ t, label }) {
  return (
    <>
      {t.columns.length > 2 && <p className="op-muted pr-scroll-hint">Scroll sideways to see every plan.</p>}
      <div className="owner-table-wrap pr-table-wrap" tabIndex={0} role="region" aria-label={label}>
        <table className="owner-table pr-table">
          <thead><tr><th scope="col">{t.first}</th>{t.columns.map((c) => <th key={c.key} scope="col">{c.name}</th>)}</tr></thead>
          <tbody>
            {t.rows.map((r) => (
              <tr key={r.key}>
                <th scope="row">
                  <span className="pr-row-name">{r.label}{r.count ? <span className="op-muted"> ({r.count})</span> : null}</span>
                  {r.popular && <Popular />}{r.notBuilt && <NotBuilt />}
                  {r.note && <small className="pr-note">{r.note}</small>}
                  {r.automations?.length > 0 && (
                    <details className="pr-names"><summary>Show the {r.automations.length} automations</summary><ul className="pr-pack-list">{r.automations.map((n) => <li key={n}>{n}</li>)}</ul></details>
                  )}
                </th>
                {r.cells.map((c, i) => <td key={t.columns[i].key} className={c.money ? "num" : ""}><Value r={c} /></td>)}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  );
}
