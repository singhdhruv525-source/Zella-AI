// The Businesses desk's preview (owner decision 1 Dec 2026, "Desk with preview"): the chosen business alive beside the
// list, from the same business_detail answer as its full page: its industry's picture and colors, its journey and one
// next step (journey.js, from the server's checks), four vital numbers and its latest activity. JourneyBar and NextStep
// are also the top of the full business page (BusinessDetails.jsx), so both say the same thing (ARC-7).
import { StateTag } from "../../business/LocationsTab.jsx";
import { sortForAction, stateOf } from "../../business/locations.js";
import { formatPhone } from "../../lib/format.js";
import { deskLocations } from "../../business/locations.js";
import { useCallback, useEffect, useRef, useState } from "react";
import "./spaces.css";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import IndustryArt from "./IndustryArt.jsx";
import LiveLight from "./LiveLight.jsx";
import { displayIdentity } from "./identity.js";
import { checksOf, journeyOf, nextStepOf, statusOf } from "../../business/journey.js";
import { vitalTiles } from "../../business/vitals.js";
import { businessState, timeAgo } from "../../ownerFormat";
import { actionLabel } from "../../copy/auditActions";
import { friendlyError } from "../adminOps";

const SETTLE_MS = 400;
const STEP_WORD = { done: "Done", now: "Next", todo: "To do", unknown: "Not checked", marked: "Marked live" };

export function JourneyBar({ steps }) {
  return (
    <ol className="sp-journey" aria-label="Journey">
      {steps.map((s) => (
        <li key={s.key} className={`sp-step is-${s.state}`}>
          <i aria-hidden="true" />
          <span>{s.label}</span>
          <small>{STEP_WORD[s.state]}</small>
        </li>
      ))}
    </ol>
  );
}

// step: nextStepOf(...); onDo: runs its action; canManage: setup is only offered to admins who may manage businesses
// noOpen: on the business's own page, where "Open full page" would go nowhere
export function NextStep({ step, onDo, canManage, noOpen = false }) {
  const hideButton = (step.action.setup && !canManage) || (noOpen && step.action.open);
  return (
    <div className="sp-next">
      <div><b>{step.title}</b><span>{step.note}</span></div>
      {!hideButton && <button type="button" className="owner-primary-button" onClick={onDo}>{step.button}</button>}
    </div>
  );
}

// businessId: the chosen business; name: its name from the list, for the loading words
// locations: the business's locations list when it has 2 or more (zella_locations_list), else null: nothing new shows
// locationsError: a function that reads the pilot business's locations again; locationsState says whether the list
// couldn't be read ("error") or is the one kept after a failed refresh ("stale", shown as possibly out of date, UX-1)
export default function BusinessPreview({ businessId, name, onOpen, onSetup, canManage, locations = null, locationsState = null, locationsError = null, onOpenLocations }) {
  // forId: the business the answer (or failure) belongs to; until it is the chosen one, the preview is loading
  const [state, setState] = useState({ data: null, error: "", forId: null });
  const request = useRef(0);
  const load = useCallback(async () => {
    const mine = ++request.current;
    try {
      const data = await callOwnerFunction("business_detail", { businessId });
      if (mine !== request.current) return;   // another business was chosen meanwhile
      setState({ data, error: "", forId: businessId });
    } catch (e) {
      if (mine !== request.current) return;
      setState({ data: null, error: friendlyError(e), forId: businessId });
    }
  }, [businessId]);
  // load once the choice has settled: business_detail records a view of the business (BIZ-22), so a row passed over
  // with the arrow keys is never loaded or logged
  useEffect(() => {
    const t = setTimeout(load, SETTLE_MS);
    return () => clearTimeout(t);
  }, [load]);
  const retry = () => { setState((s) => ({ ...s, error: "", forId: null })); load(); };

  const current = state.forId === businessId;
  const data = current && state.data?.business?.id === businessId ? state.data : null;
  if (!data) {
    return (
      <section className="sp-preview" role="region" aria-label="Business preview">
        <p className="sp-preview-msg">
          {current && state.error ? <>This business didn't load: {state.error} <button type="button" className="op-link" onClick={retry}>Try again</button></> : `Loading ${name ?? "this business"}…`}
        </p>
      </section>
    );
  }
  const b = data.business;
  const locSum = deskLocations(locations);
  const id = displayIdentity({ identity: data.industryIdentity });
  const st = businessState(b);
  const checks = checksOf(data);
  const steps = journeyOf(checks.rows, checks.live);
  const step = nextStepOf(checks.rows, checks.live, checks);
  const status = statusOf(checks, data.receptionist?.status);
  // setup on a live business goes through its page, where editing a live business asks first (COM-04 option B)
  const doStep = () => (step.action.tab ? onOpen(b.id, step.action.tab) : step.action.setup ? (checks.live ? onOpen(b.id) : onSetup(b.id)) : onOpen(b.id));
  const activity = Array.isArray(data.activity) ? data.activity.slice(0, 3) : [];
  return (
    <section className="sp-preview" role="region" aria-labelledby="sp-preview-name" style={{ "--ind-tint": id.tint, "--ind-deep": id.deep, "--ind-ink": id.ink }}>
      <header className="sp-preview-head">
        <div>
          <small>{data.industryName}</small>
          <h2 id="sp-preview-name">{b.name}</h2>
          {status?.tone === "live" ? <LiveLight live label={status.label} /> : <span className="sp-preview-stage">{status ? status.label : st.label}</span>}
        </div>
        <IndustryArt identity={id} className="sp-preview-art" />
      </header>
      <div className="sp-preview-body">
        <JourneyBar steps={steps} />
        <NextStep step={step} onDo={doStep} canManage={canManage} />
        <dl className="sp-preview-vitals">
          {vitalTiles(data).slice(0, 4).map((t) => (locSum && t.label === "Phone number" ? { label: "Locations", value: locSum.count, note: locSum.notLive ? `${locSum.notLive} not live` : "All live" } : t)).map((t) => (
            <div key={t.label}><dt>{t.label}</dt><dd>{t.value}</dd>{t.note && <small>{t.note}</small>}</div>
          ))}
        </dl>
        {!locations && locationsError && (
          <p className="lc-errline" role="status">This business's locations couldn't be loaded. <button type="button" className="lc-link" onClick={() => locationsError()}>Try again</button></p>
        )}
        {locations && locationsState === "stale" && (
          <p className="lc-warnline" role="status">Couldn't refresh this business's locations, so these may be out of date.{locationsError && <> <button type="button" className="lc-link" onClick={() => locationsError()}>Try again</button></>}</p>
        )}
        {locations && (
          <div className="lc-desk-locs" aria-label="Locations">
            {sortForAction(locations.items).map((l) => (
              <div key={l.id} className="lc-cloc"><StateTag state={stateOf(l)} /><div><b>{l.name}</b><small>{l.numbers?.[0] ? formatPhone(l.numbers[0].e164) : "No number yet"}</small></div></div>
            ))}
            <div><button type="button" className="owner-secondary-button" onClick={() => onOpenLocations?.(b.id)}>Open Locations</button></div>
          </div>
        )}
        {data.activityAllowed === false ? <p className="op-muted">Activity is shown to admins who can read the audit log.</p>
          : activity.length ? (
            <ul className="sp-preview-feed">{activity.map((l) => <li key={l.id}><span>{actionLabel(l.action, l.entity_type)}</span><small>{timeAgo(l.created_at)}</small></li>)}</ul>
          ) : <p className="op-muted">No activity yet.</p>}
        <div className="sp-preview-actions">
          <button type="button" className="owner-secondary-button" onClick={() => onOpen(b.id)}>Open full page</button>
        </div>
      </div>
    </section>
  );
}
