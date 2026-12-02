// The Plans area's "Price list" view: Core, Nova and Apex side by side with Custom, the add-ons by group and the
// automations by pack. Read only: only the owner sets prices (BIL-1), and changing them here comes later. Every
// amount is from integer minor units through lib/money.js; the words and rules are in admin/priceList.js. It reads
// pricing_catalog (billing.view; docs/admin/PRICING_BUILD.md section 7); a server without it says so.
import { useCallback, useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { friendlyError } from "./adminOps";
import { isUnknownAction } from "../businessList.js";
import { NOT_BUILT, addonGroups, automationPacks, limitRows, planCards, planColumns, readPriceList } from "./priceList.js";

function Muted({ children }) {
  return <span className="empty-value">{children}</span>;
}

// One table with a column per plan; it scrolls inside itself on a narrow screen (UX-21).
function PlanTable({ label, columns, rows, first }) {
  return (
    <div className="owner-table-wrap pr-table-wrap" tabIndex={0} role="region" aria-label={label}>
      <table className="owner-table pr-table">
        <thead><tr><th scope="col">{first}</th>{columns.map((c) => <th key={c.key} scope="col">{c.name}</th>)}</tr></thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.key}>
              <th scope="row">{r.head}</th>
              {r.cells.map((c) => <td key={c.plan} className={c.included ? "pr-included" : ""}>{c.muted ? <Muted>{c.text}</Muted> : c.text}</td>)}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

export default function PriceList() {
  const [state, setState] = useState({ loading: true });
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
      if (mine === request.current) setState(catalog ? { catalog } : { unavailable: true });
    } catch (e) {
      if (mine === request.current) setState((s) => ({ catalog: s.catalog, error: friendlyError(e) }));
    }
  }, []);
  useEffect(() => { Promise.resolve().then(load); }, [load]);

  const { catalog, loading, error, unavailable } = state;
  if (!catalog) {
    if (loading) return <div className="owner-empty-state op-gap" role="status" aria-busy="true"><strong>Loading the price list…</strong></div>;
    if (unavailable) {
      return (
        <div className="owner-empty-state op-gap" role="status">
          <strong>The price list isn't on this server yet</strong>
          <p>It shows here once the price catalog is installed on this server. Nothing was changed.</p>
        </div>
      );
    }
    return (
      <div className="owner-empty-state op-gap" role="alert">
        <strong>The price list didn't load</strong>
        <p>{error} Nothing was changed.</p>
        <button type="button" className="owner-secondary-button" onClick={load}>Try again</button>
      </div>
    );
  }

  const columns = planColumns(catalog);
  const cards = planCards(catalog);
  const limits = limitRows(catalog);
  const groups = addonGroups(catalog);
  const { total, packs } = automationPacks(catalog);
  return (
    <div className="pr-list">
      <p className="op-muted pr-lead">Read only. Only the Zella Voice owner sets prices; changing them here comes later. Prices are in US dollars.</p>
      {error && (
        <div className="ic-warning op-gap" role="status">
          <span>The latest refresh failed ({error}). Showing the price list loaded before.</span>
          <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>Try again</button>
        </div>
      )}

      <section className="pr-section" aria-labelledby="pr-plans-title">
        <h2 id="pr-plans-title">Plans</h2>
        <ul className="pr-cards" role="list">
          {cards.map((c) => (
            <li key={c.key} className={`owner-panel pr-card${c.custom ? " is-custom" : ""}`}>
              <div className="pr-card-head">
                <h3>{c.name}</h3>
                {c.note && <span className="pr-tag">{c.note}</span>}
              </div>
              <p className="pr-price"><strong>{c.price}</strong> <span>{c.per}</span></p>
              <dl className="pr-facts">
                <div><dt>Yearly</dt><dd>{c.yearly}</dd></div>
                <div><dt>Setup</dt><dd>{c.setup}</dd></div>
                {c.included.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
              </dl>
              {c.eligibility && <p className="op-muted pr-card-note">{c.eligibility}</p>}
            </li>
          ))}
        </ul>
      </section>

      <section className="pr-section" aria-labelledby="pr-limits-title">
        <h2 id="pr-limits-title">Limits</h2>
        <p className="op-muted">A limit marked {NOT_BUILT.toLowerCase()} is on the price list but the system doesn't enforce it yet.</p>
        <PlanTable label="Limits" first="Limit" columns={columns}
          rows={limits.map((l) => ({ key: l.key, cells: l.notBuilt ? l.cells.map((c) => ({ ...c, muted: true })) : l.cells,
            head: <>{l.label}{l.notBuilt && <span className="pr-notbuilt">{NOT_BUILT}</span>}{l.note && <small className="pr-pack-items">{l.note}</small>}</> }))} />
      </section>

      <section className="pr-section" aria-labelledby="pr-addons-title">
        <h2 id="pr-addons-title">Add ons</h2>
        <p className="op-muted">Per plan: a price, Included or Not available. Add ons have no setup fee.</p>
        {groups.map((g) => (
          <div key={g.key} className="pr-group">
            <h3>{g.title}</h3>
            {g.note && <p className="op-muted">{g.note}</p>}
            <PlanTable label={g.title} first="Add on" columns={columns} rows={g.rows.map((r) => ({ key: r.key, head: r.name, cells: r.cells }))} />
          </div>
        ))}
      </section>

      <section className="pr-section" aria-labelledby="pr-auto-title">
        <h2 id="pr-auto-title">Automations</h2>
        <p className="op-muted">{total} automations in {packs.length} packs. Own industry only: included when the pack is the business's own industry.</p>
        <PlanTable label="Automations by pack" first="Pack" columns={columns}
          rows={packs.map((p) => ({ key: p.key, cells: p.cells,
            head: <><span className="pr-pack">{p.name} ({p.automations.length})</span><small className="pr-pack-items">{p.automations.join(", ")}</small>{p.note && <small className="pr-notbuilt">{p.note}</small>}</> }))} />
      </section>
    </div>
  );
}
