import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { addLeaveGuard } from "./router";
import { tabKeyTarget } from "./business/tabs.js";
import "./OwnerPages.css";
import "./IndustryConfiguration.css";
import { Icon } from "./BusinessUI";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Pill } from "./OwnerOverview";
import { formatDate } from "./ownerFormat";
import IndustryRecords from "./IndustryRecords";
import { ReasonDialog, friendlyError } from "./admin/adminOps";
import { businessWord, modulesLosingUsers, readIndustriesAnswer, switchesOff } from "./industryModules";
import { CATALOG } from "./automationCatalog";
import { emptyAutomations } from "./industryAutomations";
import IdentityEditor from "./admin/spaces/IdentityEditor.jsx";
import IndustryBadge from "./admin/spaces/IndustryBadge.jsx";
import { useMedia } from "./admin/spaces/media.js";
import { isUnknownAction } from "./businessList.js";
import { IndustryStatus, SafetyLines, VersionsPanel } from "./admin/IndustryVersions.jsx";
import { useDraftDiff } from "./admin/useDraftDiff.js";
import {
  BOOKING_LABELS, SECTIONS, chipKeyTarget, chipOptions, deskState, draftSections, pageDeskState, headCount, launchChips, launchState, listRows, offeredWords, pageRequest,
  readIndustryPage, readiness, saveWords,
} from "./admin/industries.js";

// The Industries desk (admin redesign, page 4): the list on the left, the chosen industry beside it from 1100 px, or as
// its own view with Back on a phone. Nothing opens until the admin chooses. Each industry's editing sections sit under
// tabs; they keep today's components and save calls (one Save for the industry's draft, the colors card its own).
const BACK = "__list__";   // pendingId when Back was pressed with unsaved changes
const NEW = "__new__";     // pendingId when Add an industry was pressed with unsaved changes
const DRAFT_TABS = ["identity", "modules", "automations", "receptionist"];   // sections the Save bar saves

// CFG-05: how each industry books (industries.booking_model), in words: BOOKING_LABELS in admin/industries.js.

const TERM_ROWS = [
  { singular: "customer", plural: "customers", label: "Customers", hint: "People the business serves" },
  { singular: "staff", plural: "staff_plural", label: "Staff", hint: "People who deliver the service" },
  { singular: "service", plural: "services", label: "Services", hint: "What the business offers" },
  { singular: "appointment", plural: "appointments", label: "Appointments", hint: "Booked time slots" },
  { singular: "job", plural: "jobs", label: "Jobs", hint: "Work performed" },
  { singular: "visit", plural: "visits", label: "Visits", hint: "Each visit or service call" },
];

const VOICE_FIELDS = [
  ["caller_role", "Caller is called", "e.g. Patient"],
  ["staff_role", "Staff is called", "e.g. Provider"],
  ["booking_action", "A booking is called", "e.g. Appointment"],
  ["primary_service", "Main service", "e.g. Treatment"],
];

function toDraft(industry) {
  return {
    description: industry.description || "",
    bookingModel: industry.bookingModel ?? "",
    automationDefaults: industry.automationDefaults ? structuredClone(industry.automationDefaults) : null,
    terminology: structuredClone(industry.terminology || {}),
    modules: (industry.modules || []).map((m) => ({
      id: m.id,
      name: m.name,
      description: m.description || "",
      isActive: m.is_active,
      slug: m.slug,
    })),
  };
}

function ModuleRow({ module, users, onChange, onRemove }) {
  return (
    <div className={`ic-module ${module.isActive ? "" : "off"}`}>
      <div className="ic-module-fields">
        <input
          aria-label="Module name"
          value={module.name}
          placeholder="Module name"
          onChange={(e) => onChange({ ...module, name: e.target.value })}
        />
        <input
          aria-label="Module description"
          value={module.description}
          placeholder="Short description (optional)"
          onChange={(e) => onChange({ ...module, description: e.target.value })}
        />
      </div>
      <div className="ic-module-side">
        {module.id ? (
          <>
            <span className="op-muted">
              {module.isActive ? "Offered" : "Not offered"}
              {users !== undefined && `, ${users ? `on for ${businessWord(users)}` : "no business has it on"}`}
            </span>
            <button
              type="button"
              role="switch"
              aria-checked={module.isActive}
              aria-label={`Offer ${module.name || "module"}`}
              className={`wiz-toggle ${module.isActive ? "on" : ""}`}
              onClick={() => onChange({ ...module, isActive: !module.isActive })}
            >
              <span />
            </button>
          </>
        ) : (
          <>
            <Pill tone="info">New</Pill>
            <button type="button" className="wiz-link-danger" onClick={onRemove}>Remove</button>
          </>
        )}
      </div>
    </div>
  );
}

export default function IndustryConfiguration() {
  const [industries, setIndustries] = useState([]);
  const [loadFailed, setLoadFailed] = useState(false);   // the list didn't load: not the same as "no industries"
  const [selectedId, setSelectedId] = useState(null);
  const [draft, setDraftState] = useState(null);
  const [pendingId, setPendingId] = useState(null);
  const [pendingReload, setPendingReload] = useState(false);   // Try again would replace unsaved changes: ask first
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [creating, setCreating] = useState(false);
  const [newIndustry, setNewIndustry] = useState({ name: "", description: "", copyFromId: "" });
  const [filter, setFilter] = useState("");
  const [usageRead, setUsageRead] = useState({ id: null, at: null, modules: null });   // module id -> businesses with it on
  const [usageTick, setUsageTick] = useState(0);   // a refused switch off counts again, keeping the draft
  const [confirm, setConfirm] = useState(null);       // { kind: "modules" | "active" | "sensitive", ... }
  const [me, setMe] = useState(null);
  const [industryData, setIndustryData] = useState(false);   // the industry data migration is applied
  const [identityDirty, setIdentityDirty] = useState(false);   // the Colors and picture card has unsaved changes
  const [identityReset, setIdentityReset] = useState(0);       // a new value starts that card afresh (Discard and reload)
  const wide = useMedia("(min-width: 1100px)");
  const [chip, setChip] = useState("all");
  const [loaded, setLoaded] = useState(false);   // a list has loaded once: a failed refresh keeps it (stale)
  const [section, setSection] = useState("overview");
  const [recordsDirty, setRecordsDirty] = useState(false);   // the record types card has unsaved changes
  const [safetyDirty, setSafetyDirty] = useState(false);     // the safety lines editor has unsaved changes
  // industry_page (docs/admin/INDUSTRIES_BACKEND.md): the list from the server, paged, with exact counts. mode null
  // while the first answer is awaited, false on a server or database without it (then today's list is used).
  const [pageRead, setPageRead] = useState({ mode: null, answer: null, error: "", key: "" });
  const [launchChip, setLaunchChip] = useState("all");
  const [pageNo, setPageNo] = useState(0);
  const [pageTick, setPageTick] = useState(0);
  const [recordsInfo, setRecordsInfo] = useState({ id: null });   // what the record types card loaded, for Ready to sell
  const [visitedFor, setVisitedFor] = useState({ id: null, keys: [] });   // sections opened for this industry stay mounted
  const titleRef = useRef(null);
  const rowRefs = useRef(new Map());
  const focusRow = useRef(null);
  useEffect(() => {
    let live = true;
    callOwnerFunction("me_admin").then((m) => live && setMe(m)).catch(() => live && setMe(null));
    return () => { live = false; };
  }, []);

  const selected = industries.find((i) => i.id === selectedId) || null;

  // the list read: industry_page first; a server without the action, or a database without the function, falls back
  // to industries_list (isUnknownAction, available false). Search waits a moment after typing.
  const pageKey = JSON.stringify(pageRequest({ chip: launchChip, q: filter, page: pageNo }));
  useEffect(() => {
    if (pageRead.mode === false) return undefined;
    let live = true;
    const timer = setTimeout(() => {
      callOwnerFunction("industry_page", pageRequest({ chip: launchChip, q: filter, page: pageNo }))
        .then((a) => {
          if (!live) return;
          const read = readIndustryPage(a);
          if (read?.available === false) return setPageRead({ mode: false, answer: null, error: "", key: pageKey });
          if (!read) return setPageRead((r) => ({ ...r, mode: r.mode ?? true, error: "The list answer couldn't be read.", key: pageKey }));
          setPageRead({ mode: true, answer: read, error: "", key: pageKey });
        })
        .catch((e) => {
          if (!live) return;
          if (isUnknownAction(e)) return setPageRead({ mode: false, answer: null, error: "", key: pageKey });
          setPageRead((r) => ({ ...r, mode: r.mode ?? true, error: friendlyError(e), key: pageKey }));
        });
    }, pageRead.answer ? 250 : 0);
    return () => { live = false; clearTimeout(timer); };
    // pageRead.mode and answer are read only to choose the delay; the request depends on the filters and the tick
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pageKey, pageTick]);
  const paged = pageRead.mode === true;
  const versionsRead = useDraftDiff(selectedId, paged);
  const isOwner = me?.role === "zella_owner";
  const canConfigure = Boolean(me?.permissions?.includes("platform.configure"));
  const refreshAll = () => { setPageTick((t) => t + 1); versionsRead.reload(); };

  // Counts what the person does in the editor (edits and switching industry), so a list answer that arrives after
  // they changed something never replaces their work.
  const changesRef = useRef(0);
  const selectedRef = useRef(null);
  useEffect(() => { selectedRef.current = selectedId; }, [selectedId]);
  const setDraft = (value) => {
    changesRef.current += 1;
    setDraftState(value);
  };

  const load = useCallback(async (keepId) => {
    const changesAtStart = changesRef.current;
    setLoading(true);
    setError("");
    try {
      const data = readIndustriesAnswer(await callOwnerFunction("industries_list"));
      if (!data) throw new Error("EMPTY_ANSWER");
      setIndustries(data.industries);
      setIndustryData(data.industryData);
      setLoadFailed(false);
      setLoaded(true);
      // Changed while this was loading: keep the open industry and its draft as they are, if it is still in the list.
      const current = data.industries.find((i) => i.id === selectedRef.current);
      if (changesRef.current !== changesAtStart && current) {
        // opened before the list arrived: its settings are here now (an existing draft is kept)
        setDraftState((d) => d ?? toDraft(current));
        return;
      }
      // nothing is chosen until the admin chooses: only the industry already open (or just created) stays open
      const next = data.industries.find((i) => i.id === keepId) || null;
      setSelectedId(next?.id ?? null);
      setDraftState(next ? toDraft(next) : null);
    } catch {
      // One plain message with Try again in the list (A40, A41), never the raw error text.
      setLoadFailed(true);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    load(null);
  }, [load]);

  // Per module counts for the open industry (read in pages on the server, so they stay right past 1,000 rows).
  useEffect(() => {
    if (!selectedId) return undefined;
    let live = true;
    callOwnerFunction("industry_module_usage", { industryId: selectedId })
      // a missing or malformed answer is "couldn't count", never "no business uses it"
      .then((data) => live && setUsageRead({ id: selectedId, at: industries, tick: usageTick,
        modules: data?.modules && typeof data.modules === "object" && !Array.isArray(data.modules) ? data.modules : undefined }))
      .catch(() => live && setUsageRead({ id: selectedId, at: industries, tick: usageTick, modules: undefined }));
    return () => { live = false; };
  }, [selectedId, industries, usageTick]);
  // null while counting, undefined when the count failed
  const usage = usageRead.id === selectedId && usageRead.at === industries && usageRead.tick === usageTick ? usageRead.modules : null;

  const dirty = useMemo(() => {
    if (!selected || !draft) return false;
    return JSON.stringify(toDraft(selected)) !== JSON.stringify(draft);
  }, [selected, draft]);
  // anything unsaved on the page, the colors card included: switching industry or reloading asks first
  const unsaved = dirty || identityDirty || recordsDirty || safetyDirty;
  // leaving the page (side menu, Back, a link) with unsaved edits asks first, like the business wizard (UX-5)
  const unsavedRef = useRef(false);
  useEffect(() => { unsavedRef.current = unsaved; }, [unsaved]);
  useEffect(() => addLeaveGuard(() => unsavedRef.current), []);
  // tagged with the industry the record types card loaded, never the one chosen when the answer arrived
  const recordsLoaded = useCallback((info) => setRecordsInfo({ ...info }), []);
  const records = recordsInfo.id === selectedId ? recordsInfo : null;

  // focus after the screen changes: to the title when a phone opens an industry, back to the row on Back
  useEffect(() => {
    if (!wide && (selectedId || creating)) titleRef.current?.focus();
  }, [selectedId, creating, wide]);
  useEffect(() => {
    if (focusRow.current && !selectedId && !creating) {
      const id = focusRow.current;
      focusRow.current = null;
      rowRefs.current.get(id)?.focus();
    }
  });

  function select(id) {
    if (id === selectedId) return;
    if (unsaved) {
      setPendingReload(false);
      setPendingId(id);
      return;
    }
    open(id);
    setError("");
    setCreating(false);
  }

  // id null: back to the list (a phone's Back), focus returning to the row the admin left
  function open(id) {
    const industry = id ? industries.find((i) => i.id === id) : null;
    if (!id && selectedId) focusRow.current = selectedId;
    changesRef.current += 1;
    // a row from industry_page whose settings didn't come with industries_list opens as "didn't load", not nothing
    setSelectedId(id || null);
    setDraftState(industry ? toDraft(industry) : null);
    setNotice("");
  }

  function discardAndSwitch() {
    const to = pendingId;
    setPendingId(null);
    if (to === NEW) {
      open(null);
      setIdentityReset((n) => n + 1);
      setCreating(true);
      return;
    }
    open(to === BACK ? null : to);
  }

  // a phone's Back: unsaved changes are confirmed first, like switching industry (UX-5)
  function back() {
    if (creating) { setCreating(false); return; }
    if (unsaved) { setPendingReload(false); setPendingId(BACK); return; }
    open(null);
  }

  function startCreating() {
    if (unsaved) {
      setPendingReload(false);
      setPendingId(NEW);
      return;
    }
    open(null);
    setPendingId(null);
    setCreating(true);
    setNotice("");
    setError("");
  }

  function pickSection(key) {
    setSection(key);
    setVisitedFor((v) => ({ id: selectedId, keys: [...(v.id === selectedId ? v.keys : []), key] }));
  }

  // Try again after a failed refresh: a successful answer replaces the open draft, so unsaved changes are confirmed first.
  function retry() {
    if (unsaved) {
      setPendingId(null);
      setPendingReload(true);
      return;
    }
    refreshAll();
    load(selectedId);
  }

  function discardAndReload() {
    setPendingReload(false);
    setIdentityReset((n) => n + 1);
    setNotice("");
    refreshAll();
    load(selectedId);
  }

  const setTerm = (key, value) =>
    setDraft((d) => ({ ...d, terminology: { ...d.terminology, [key]: value } }));

  const setVoice = (key, value) =>
    setDraft((d) => ({
      ...d,
      terminology: { ...d.terminology, voice: { ...(d.terminology.voice || {}), [key]: value } },
    }));

  const setModule = (index, module) =>
    setDraft((d) => ({ ...d, modules: d.modules.map((m, i) => (i === index ? module : m)) }));

  function save() {
    setError("");
    setNotice("");
    const switchingOff = switchesOff(selected.modules, draft.modules);
    if (switchingOff && usage === undefined) return setError("Couldn't count the businesses using these modules. Reload the page before switching one off.");
    if (switchingOff && usage === null) return setError("Still counting the businesses using these modules. Try again in a moment.");
    const losing = modulesLosingUsers(selected.modules, draft.modules, usage);
    if (losing.length) return setConfirm({ kind: "modules", losing });
    return send([], "").catch((err) => {
      // 409: businesses started using a module since it was counted. Count again (the draft stays), so the next Save
      // shows who loses it and asks for confirmation.
      if (err?.status === 409) {
        setUsageTick((t) => t + 1);
        return setError("Some businesses have started using a module you are switching off. Save again to see who loses it.");
      }
      return setError(friendlyError(err));
    });
  }

  // Errors go back to the caller: the confirm dialog shows them in place, a plain save shows them on the page.
  async function send(confirmOff, reason) {
    setSaving(true);
    try {
      await callOwnerFunction("industry_save", {
        industryId: selectedId,
        description: draft.description,
        terminology: draft.terminology,
        modules: draft.modules,
        confirmOff,
        reason,
        ...(industryData ? { bookingModel: draft.bookingModel || null, automationDefaults: draft.automationDefaults } : {}),
      });
      setNotice(`${selected.name} saved. It reached every business in ${selected.name} at once.`);
      refreshAll();
      await load(selectedId);
    } finally {
      setSaving(false);
    }
  }

  async function setSensitive(sensitive, reason) {
    const data = await callOwnerFunction("industry_set_sensitive", { industryId: selectedId, sensitive, reason, confirm: true });
    setNotice(`${data.name} is ${sensitive ? "sensitive: staff never see call transcripts" : "no longer sensitive: staff may see call transcripts where the owner allows"}.`);
    await load(selectedId);
  }

  async function setActive(active, reason) {
    const data = await callOwnerFunction("industry_set_active", { industryId: selectedId, active, reason });
    setNotice(`${data.name} is ${active ? "active again and offered for new businesses" : "inactive. It isn't offered for new businesses"}.`);
    await load(selectedId);
  }

  async function create(event) {
    event.preventDefault();
    setSaving(true);
    setError("");
    try {
      const data = await callOwnerFunction("industry_create", newIndustry);
      setCreating(false);
      setNewIndustry({ name: "", description: "", copyFromId: "" });
      setNotice(`${data.name} added${data.modules ? ` with ${data.modules} modules` : ""}.`);
      refreshAll();
      await load(data.industryId);
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setSaving(false);
    }
  }

  const pageAnswer = paged ? pageRead.answer : null;
  const chips = paged ? launchChips(pageAnswer?.totals) : chipOptions(industries, { industryData });
  const chipNow = paged ? launchChip : chips.some((c) => c.key === chip) ? chip : "all";
  const setChipNow = (key) => { if (paged) { setLaunchChip(key); setPageNo(0); } else setChip(key); };
  const rows = paged ? pageAnswer?.rows ?? [] : listRows(industries, { chip: chipNow, q: filter });
  const state = paged
    ? pageDeskState(pageRead, pageKey)
    : pageRead.mode === null ? "loading" : deskState({ loading, loadFailed, loaded, count: industries.length });
  const pageRow = paged ? pageAnswer?.rows.find((r) => r.id === selectedId) : null;
  const businessesFact = pageRow?.businesses != null ? pageRow.using
    : versionsRead.diff?.businesses_affected ? `${versionsRead.diff.businesses_affected.total.toLocaleString("en-US")}, ${versionsRead.diff.businesses_affected.live.toLocaleString("en-US")} live`
    : Number.isInteger(selected?.businessCount) ? selected.businessCount.toLocaleString("en-US") : "Not counted";
  const total = paged ? pageAnswer?.totals?.all ?? null : industries.length;
  const terms = draft?.terminology || {};
  const voice = terms.voice || {};
  const activeModules = draft?.modules.filter((m) => m.isActive).length ?? 0;
  // a chosen industry whose settings didn't load is open too, so a phone shows it alone with Back
  const isOpen = creating || Boolean(selectedId);
  const unsavedTabs = selected && draft ? draftSections(toDraft(selected), draft, identityDirty, recordsDirty, safetyDirty) : [];
  // the list is one tab stop (roving): the open row, else the first
  const rovingId = rows.some((r) => r.id === selectedId) ? selectedId : rows[0]?.id;
  const rowKeys = (e) => {
    if (!["ArrowDown", "ArrowUp", "Home", "End"].includes(e.key)) return;
    const at = rows.findIndex((r) => r.id === e.target.dataset?.id);
    if (at < 0) return;
    e.preventDefault();
    const n = e.key === "Home" ? 0 : e.key === "End" ? rows.length - 1 : Math.min(rows.length - 1, Math.max(0, at + (e.key === "ArrowDown" ? 1 : -1)));
    rowRefs.current.get(rows[n].id)?.focus();
  };
  const visited = new Set([...(visitedFor.id === selectedId ? visitedFor.keys : []), section]);
  const panel = (key) => ({ role: "tabpanel", id: `ind-panel-${key}`, "aria-labelledby": `ind-tab-${key}`, className: "ind-panel" });

  const chipKeys = (e) => {
    const i = chips.findIndex((c) => c.key === chipNow);
    const n = chipKeyTarget(e.key, i, chips.length);
    if (n === null) return;
    e.preventDefault();
    setChipNow(chips[n].key);
    e.currentTarget.querySelectorAll('[role="radio"]')[n]?.focus();
  };

  const warnings = (
    <>
      {pendingId && (
        <div className="ic-warning">
          <span>You have unsaved changes to {selected?.name}.</span>
          <div>
            <button type="button" className="owner-secondary-button op-small" onClick={() => setPendingId(null)}>
              Keep editing
            </button>
            <button type="button" className="owner-secondary-button op-small ic-discard" onClick={discardAndSwitch}>
              {pendingId === BACK ? "Discard and go back" : pendingId === NEW ? "Discard and add an industry" : "Discard and switch"}
            </button>
          </div>
        </div>
      )}

      {pendingReload && unsaved && (
        <div className="ic-warning">
          <span>You have unsaved changes to {selected?.name}. Loading the list again replaces them.</span>
          <div>
            <button type="button" className="owner-secondary-button op-small" onClick={() => setPendingReload(false)}>
              Keep editing
            </button>
            <button type="button" className="owner-secondary-button op-small ic-discard" onClick={discardAndReload}>
              Discard and reload
            </button>
          </div>
        </div>
      )}
    </>
  );

  const showList = wide || !isOpen;

  return (
    <section className="owner-page ind-desk-page">
      <div className="sp-bpage-head sp-vdesk-head">
        <div className="sp-vdesk-title">
          <h1 className="sp-bpage-title">Industries</h1>
          {Number.isInteger(total) && <span className="op-muted">{headCount({ length: total })}</span>}
          <span className="op-muted ind-subtitle">Defaults every business starts from.</span>
        </div>
        <button
          type="button"
          className="owner-secondary-button"
          onClick={startCreating}
          disabled={saving || state === "error"}
        >
          <Icon name="add" size="sm" />Add an industry
        </button>
      </div>

      {notice && <div className="ic-notice op-gap" role="status">{notice}</div>}
      {error && <div className="owner-form-error op-gap" role="alert">{error}</div>}
      {state === "stale" && !loading && (
        <div className="ic-warning op-gap" role="status">
          <span>Refresh didn't work. Showing the industries that loaded before.</span>
          <div><button type="button" className="owner-secondary-button op-small" onClick={retry}>Try again</button></div>
        </div>
      )}

      {showList && (
        <div className="sp-stages" role="radiogroup" aria-label="Show" onKeyDown={chipKeys}>
          {chips.map((c) => (
            <button key={c.key} type="button" role="radio" aria-checked={chipNow === c.key} tabIndex={chipNow === c.key ? 0 : -1}
              className={`sp-stage ind-chip${chipNow === c.key ? " is-on" : ""}`} onClick={() => setChipNow(c.key)}>
              <span>{c.label}</span>{(paged || loaded) && Number.isInteger(c.count) && <b>{c.count.toLocaleString("en-US")}</b>}
            </button>
          ))}
        </div>
      )}

      <div className="sp-desk ind-desk" data-wide={wide ? "true" : "false"}>
        {showList && (
          <section className="sp-desk-list" aria-label="Industries">
            <div className="sp-desk-tools">
              <label className="sp-desk-search ind-search">
                <span className="bl-sr">Find an industry</span>
                <input type="search" value={filter} onChange={(e) => { setFilter(e.target.value); setPageNo(0); }} placeholder="Find an industry" />
              </label>
            </div>
            {state === "loading" ? (
              <ul className="sp-blist ind-skeleton" role="status" aria-busy="true" aria-label="Loading industries">
                {[0, 1, 2, 3, 4].map((n) => <li key={n}><span className="ind-skel-badge" /><span className="ind-skel-line" /></li>)}
              </ul>
            ) : state === "error" ? (
              <div className="owner-empty-state" role="alert">
                <strong>Industries didn't load</strong>
                <p>Nothing was changed. Try again.</p>
                <button type="button" className="owner-secondary-button" onClick={retry} disabled={loading}>Try again</button>
              </div>
            ) : state === "empty" ? (
              <div className="owner-empty-state">
                <strong>No industries yet</strong>
                <p>Industries are added as reviewed configuration, then show here.</p>
              </div>
            ) : rows.length === 0 ? (
              <div className="owner-empty-state">
                <strong>{filter.trim() ? `No industry matches "${filter.trim()}"` : "No industries here"}</strong>
                <p>Clear the search to see all {industries.length.toLocaleString("en-US")}.</p>
                <button type="button" className="owner-secondary-button" onClick={() => { setFilter(""); setChipNow("all"); }}>Clear the search</button>
              </div>
            ) : (
              <ul className="sp-blist" role="list" onKeyDown={rowKeys}>
                {rows.map((r) => (
                  <li key={r.id}>
                    <button
                      type="button"
                      className="sp-brow ind-row"
                      ref={(el) => (el ? rowRefs.current.set(r.id, el) : rowRefs.current.delete(r.id))}
                      aria-current={r.id === selectedId && !creating ? "true" : undefined}
                      tabIndex={r.id === rovingId ? 0 : -1}
                      data-id={r.id}
                      onClick={() => select(r.id)}
                    >
                      <IndustryBadge identity={r.identity} name={r.name} />
                      <span className="sp-brow-text">
                        <b>{r.name}</b>
                        <small>{[r.using, r.version, r.offered ? "" : "Not offered", r.changed].filter(Boolean).join(", ")}</small>
                        {r.tags.length > 0 && <span className="ind-row-tags">{r.tags.map((t) => <Pill key={t} tone="neutral">{t}</Pill>)}</span>}
                      </span>
                      <span className="ind-row-launch"><Pill tone={r.launch.tone}>{r.launch.word}</Pill></span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
            {paged && pageAnswer && pageAnswer.total > pageAnswer.size && (
              <div className="sp-desk-foot">
                <span>Showing {(pageAnswer.page * pageAnswer.size + 1).toLocaleString("en-US")} to {Math.min(pageAnswer.total, (pageAnswer.page + 1) * pageAnswer.size).toLocaleString("en-US")} of {pageAnswer.total.toLocaleString("en-US")}</span>
                <div className="bl-pager">
                  <button type="button" className="owner-secondary-button sm" disabled={pageAnswer.page === 0} onClick={() => setPageNo(pageAnswer.page - 1)}>Previous</button>
                  <button type="button" className="owner-secondary-button sm" disabled={(pageAnswer.page + 1) * pageAnswer.size >= pageAnswer.total} onClick={() => setPageNo(pageAnswer.page + 1)}>Next</button>
                </div>
              </div>
            )}
          </section>
        )}

        {creating ? (
          <section className="sp-preview ind-detail" role="region" aria-labelledby="ind-title">
            <header className="ind-detail-head">
              {!wide && <button type="button" className="op-back" onClick={back}><Icon name="arrow_back" size="sm" />Back to industries</button>}
              <h2 id="ind-title" tabIndex={-1} ref={titleRef}>Add an industry</h2>
            </header>
            <form className="wiz-section" onSubmit={create}>
              <div className="wiz-section-head">
                <div>
                  <p>Start from an existing industry's words and modules, then adjust them.</p>
                </div>
              </div>
              <div className="owner-form-grid">
                <label className="owner-field">
                  <span>Industry name</span>
                  <input
                    value={newIndustry.name}
                    onChange={(e) => setNewIndustry({ ...newIndustry, name: e.target.value })}
                    required
                  />
                </label>
                <label className="owner-field">
                  <span>Start from</span>
                  <select
                    value={newIndustry.copyFromId}
                    onChange={(e) => setNewIndustry({ ...newIndustry, copyFromId: e.target.value })}
                  >
                    <option value="">Start empty</option>
                    {industries.map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}
                  </select>
                </label>
                <label className="owner-field wiz-field-full">
                  <span>Description</span>
                  <input
                    value={newIndustry.description}
                    onChange={(e) => setNewIndustry({ ...newIndustry, description: e.target.value })}
                  />
                </label>
              </div>
              <div className="ic-actions">
                <button type="button" className="owner-secondary-button" onClick={() => setCreating(false)} disabled={saving}>
                  Cancel
                </button>
                <button type="submit" className="owner-primary-button" disabled={saving || !newIndustry.name.trim()}>
                  {saving ? "Adding…" : "Add industry"}
                </button>
              </div>
            </form>
          </section>
        ) : selected && draft ? (
          <section className="sp-preview ind-detail" role="region" aria-labelledby="ind-title">
            <header className="ind-detail-head ic-detail-head">
              <div className="ic-detail-title">
                {!wide && <button type="button" className="op-back" onClick={back}><Icon name="arrow_back" size="sm" />Back to industries</button>}
                <div className="ind-detail-name">
                  <IndustryBadge identity={selected.identity} name={selected.name} />
                  <h2 id="ind-title" tabIndex={-1} ref={titleRef}>{selected.name}</h2>
                </div>
                <p className="ic-detail-meta">
                  {selected.is_active ? "Offered to new businesses" : "Not offered when a business is created"}
                  {selected.configUpdatedAt ? `, updated ${formatDate(selected.configUpdatedAt)}` : ""}
                </p>
              </div>
              {!selected.is_active && (
                <div className="ic-detail-actions">
                  {dirty && <span className="ic-disabled-reason">Save or discard your changes first</span>}
                  <button
                    type="button"
                    className="owner-secondary-button"
                    onClick={() => { setNotice(""); setError(""); setConfirm({ kind: "active", active: true }); }}
                    disabled={saving || dirty}
                  >
                    Reactivate
                  </button>
                </div>
              )}
            </header>


            <div className="ind-tabs" role="tablist" aria-label="Industry sections">
              {SECTIONS.map((t, i) => {
                const changed = unsavedTabs.includes(t.key);
                return (
                  <button
                    key={t.key}
                    id={`ind-tab-${t.key}`}
                    type="button"
                    role="tab"
                    aria-selected={section === t.key}
                    aria-controls={`ind-panel-${t.key}`}
                    aria-label={changed ? `${t.label}, unsaved changes` : undefined}
                    tabIndex={section === t.key ? 0 : -1}
                    className={`ind-tab${section === t.key ? " is-on" : ""}`}
                    onClick={() => pickSection(t.key)}
                    onKeyDown={(event) => {
                      const next = tabKeyTarget(event.key, i, SECTIONS.length, "horizontal");
                      if (next === null) return;
                      event.preventDefault();
                      pickSection(SECTIONS[next].key);
                      event.currentTarget.parentElement.querySelectorAll('[role="tab"]')[next]?.focus();
                    }}
                  >
                    <span>{t.label}</span>
                    {changed && <em>Unsaved</em>}
                  </button>
                );
              })}
            </div>

            {visited.has("overview") && (
              <div {...panel("overview")} hidden={section !== "overview"}>
                <dl className="ind-facts">
                  <div><dt>Businesses using this industry</dt><dd>{businessesFact}</dd></div>
                  {!paged && <div><dt>Launch state</dt><dd><Pill tone={launchState(selected).tone}>{launchState(selected).word}</Pill></dd></div>}
                  <div><dt>New businesses</dt><dd>{offeredWords(selected)}</dd></div>
                </dl>

                {paged && (
                  <>
                    <IndustryStatus industryId={selected.id} name={selected.name} diff={versionsRead.diff} isOwner={isOwner}
                      onChanged={(words) => { setNotice(words); refreshAll(); }} />
                    <VersionsPanel industryId={selected.id} name={selected.name} read={versionsRead} canConfigure={canConfigure} isOwner={isOwner}
                      onPublished={(words) => { setNotice(words); setPageTick((t) => t + 1); }} />
                  </>
                )}

                <div className="ic-apply" role="note">
                  <Icon name="info" className="ic-apply-icon" />
                  <div>
                    <p>
                      <strong>How changes apply.</strong> Saved changes on Identity, Modules and terms, Records,
                      Automations and AI receptionist reach every business in this industry at once. New words show straight
                      away, unless a business has customized that word. Switching a module off removes it from every business
                      that has it on, and you see how many before it saves.
                      {paged ? " Safety lines are different: they save into a draft, and publishing a draft changes no business until accepting updates is built." : ""}
                    </p>
                    <details className="ic-apply-more">
                      <summary>More about changes</summary>
                      <p>
                        Words a business has customized stay as they are. Switching a module off removes it at once from
                        every business in this industry that has it on. Switching it back on gives it back to them.
                      </p>
                    </details>
                  </div>
                </div>

                <section className="wiz-section" aria-labelledby="ind-ready-title">
                  <h3 id="ind-ready-title">Ready to sell</h3>
                  <p className="op-muted">An industry launches only when every check passes and a pilot business signs off.</p>
                  <ul className="ind-checklist">
                    {readiness(selected, { records }).map((check) => (
                      <li key={check.label}>
                        <span><b>{check.label}</b>{check.detail && <small>{check.detail}</small>}</span>
                        <Pill tone={check.tone}>{check.word}</Pill>
                      </li>
                    ))}
                  </ul>
                </section>

                {selected.is_active && (
                  <section className="wiz-section ic-danger" aria-labelledby="ic-danger-title">
                    <h3 id="ic-danger-title">Offer to new businesses</h3>
                    <div className="ic-danger-row">
                      <div>
                        <strong>Deactivate {selected.name}</strong>
                        <small>
                          It stops being offered when a business is created. The {businessWord(selected.businessCount)} already
                          in it keep working as they are.
                        </small>
                      </div>
                      <div className="ic-danger-action">
                        {dirty && <span className="ic-disabled-reason">Save or discard your changes first</span>}
                        <button
                          type="button"
                          className="owner-secondary-button ic-danger-button"
                          onClick={() => { setNotice(""); setError(""); setConfirm({ kind: "active", active: false }); }}
                          disabled={saving || dirty}
                        >
                          Deactivate
                        </button>
                      </div>
                    </div>
                  </section>
                )}
              </div>
            )}

            {visited.has("identity") && (
              <div {...panel("identity")} hidden={section !== "identity"}>
                <section className="wiz-section">
                  <div className="wiz-section-head">
                    <div>
                      <h3>Description</h3>
                    </div>
                  </div>
                  <input
                    className="ic-input"
                    aria-label="Description"
                    value={draft.description}
                    onChange={(e) => setDraft({ ...draft, description: e.target.value })}
                    placeholder="What kind of businesses this covers"
                  />
                </section>

                {industryData && (
                  <section className="wiz-section">
                    <div className="wiz-section-head">
                      <div>
                        <h3>Privacy and booking</h3>
                        <p>Protections and booking every business in {selected.name} starts with.</p>
                      </div>
                    </div>
                    <div className="ic-module">
                      <div className="ic-module-fields">
                        <strong>Hide transcripts from staff</strong>
                        <span className="op-muted">{selected.sensitive
                          ? "Only owners, admins and managers read call transcripts."
                          : "Staff can read transcripts where the business owner allows it."}</span>
                      </div>
                      <div className="ic-module-side">
                        <Pill tone="neutral">{selected.sensitive ? "On" : "Off"}</Pill>
                        {me?.role === "zella_owner" ? (
                          <button type="button" className="owner-secondary-button op-small" disabled={saving || dirty}
                            title={dirty ? "Save or discard your changes first" : undefined}
                            onClick={() => { setNotice(""); setError(""); setConfirm({ kind: "sensitive", sensitive: !selected.sensitive }); }}>
                            {selected.sensitive ? "Turn off" : "Turn on"}
                          </button>
                        ) : <span className="op-muted">Only the Zella Voice owner can change this.</span>}
                      </div>
                    </div>
                    <label className="owner-field op-gap-top">
                      <span>Booking model</span>
                      <select value={draft.bookingModel} onChange={(e) => setDraft({ ...draft, bookingModel: e.target.value })}>
                        <option value="">Not set</option>
                        {Object.entries(BOOKING_LABELS).map(([k, label]) => <option key={k} value={k}>{label}</option>)}
                      </select>
                    </label>
                  </section>
                )}

                <IdentityEditor key={`identity-${selected.id}-${identityReset}`} industry={selected} onDirtyChange={setIdentityDirty} canEdit={Boolean(me?.permissions?.includes("platform.configure"))} onSaved={(identity) => setIndustries((list) => list.map((i) => (i.id === selected.id ? { ...i, identity } : i)))} />

              </div>
            )}

            {visited.has("modules") && (
              <div {...panel("modules")} hidden={section !== "modules"}>
                <section className="wiz-section">
                  <div className="wiz-section-head">
                    <div>
                      <h3>Modules</h3>
                      <p>Modules offered to businesses in this industry. Switching one off stops offering it and removes it from every business that has it on. Modules are never deleted.</p>
                    </div>
                    <Pill>{activeModules} offered</Pill>
                  </div>
                  <div className="ic-modules">
                    {draft.modules.length === 0 && <div className="wiz-empty">No modules yet.</div>}
                    {draft.modules.map((module, index) => (
                      <ModuleRow
                        key={module.id || `new-${index}`}
                        module={module}
                        users={module.id && usage ? usage[module.id] ?? 0 : undefined}
                        onChange={(m) => setModule(index, m)}
                        onRemove={() => setDraft({ ...draft, modules: draft.modules.filter((_, i) => i !== index) })}
                      />
                    ))}
                  </div>
                  <button
                    type="button"
                    className="owner-secondary-button op-gap-top"
                    onClick={() => setDraft({ ...draft, modules: [...draft.modules, { name: "", description: "", isActive: true }] })}
                  >
                    <Icon name="add" size="sm" />Add module
                  </button>
                </section>

                <section className="wiz-section">
                  <div className="wiz-section-head">
                    <div>
                      <h3>Words</h3>
                      <p>The words businesses in {selected.name} see for their customers, bookings and team. Empty boxes fall back to generic words.</p>
                      <p className="op-muted">English only. Spanish terms come with languages.</p>
                    </div>
                  </div>
                  <div className="wiz-term-table">
                    <div className="wiz-term-head"><span>Term</span><span>Singular</span><span>Plural</span></div>
                    {TERM_ROWS.map((row) => (
                      <div className="wiz-term-row" key={row.singular}>
                        <div>
                          <strong>{row.label}</strong>
                          <small>{row.hint}</small>
                        </div>
                        {[row.singular, row.plural].map((key) => (
                          <input
                            key={key}
                            aria-label={`${row.label} ${key === row.singular ? "singular" : "plural"}`}
                            value={terms[key] || ""}
                            onChange={(e) => setTerm(key, e.target.value)}
                          />
                        ))}
                      </div>
                    ))}
                  </div>
                </section>
              </div>
            )}

            {/* always mounted: its answer feeds Ready to sell and its unsaved edits count for the guards */}
            <div {...panel("records")} hidden={section !== "records"}>
              <IndustryRecords key={selected.id} industryId={selected.id} industryName={selected.name} onDirtyChange={setRecordsDirty} onState={recordsLoaded} />
            </div>

            {visited.has("services") && (
              <div {...panel("services")} hidden={section !== "services"}>
                <section className="wiz-section">
                  <div className="wiz-section-head">
                    <div>
                      <h3>Default services</h3>
                      <p>Each business sets its own services during setup. Industry default services can't be edited on this page yet.</p>
                    </div>
                    <Pill tone="neutral">Not built yet</Pill>
                  </div>
                </section>
              </div>
            )}

            {visited.has("automations") && (
              <div {...panel("automations")} hidden={section !== "automations"}>
                {industryData ? (
                  <section className="wiz-section">
                    <div className="wiz-section-head">
                      <div>
                        <h3>Default automations</h3>
                        <p>Which automations a new business in this industry starts with. Each business can still change its own.
                          {draft.automationDefaults ? "" : " Not set for this industry, so it uses the standard set below."}</p>
                      </div>
                    </div>
                    <div className="ic-modules">
                      {CATALOG.map(([type, title]) => {
                        const set = draft.automationDefaults ?? emptyAutomations();
                        const on = Boolean(set[type]?.enabled);
                        return (
                          <div key={type} className={`ic-module ${on ? "" : "off"}`}>
                            <div className="ic-module-fields"><strong>{(([c, ...rest]) => c.toUpperCase() + rest.join(""))(title("Appointment"))}</strong></div>
                            <div className="ic-module-side">
                              <span className="op-muted">{on ? "On" : "Off"}</span>
                              <button type="button" role="switch" aria-checked={on} aria-label={`Start new businesses with ${title("appointment")}`}
                                className={`wiz-toggle ${on ? "on" : ""}`}
                                onClick={() => {
                                  const next = structuredClone(set);
                                  next[type] = { enabled: !on, settings: next[type]?.settings ?? {} };
                                  setDraft({ ...draft, automationDefaults: next });
                                }}>
                                <span />
                              </button>
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  </section>
                ) : (
                  <section className="wiz-section">
                    <div className="wiz-section-head">
                      <div>
                        <h3>Default automations</h3>
                        <p>This server doesn't store industry automation defaults yet, so new businesses start with the standard set.</p>
                      </div>
                      <Pill tone="neutral">Not available yet</Pill>
                    </div>
                  </section>
                )}
              </div>
            )}

            {visited.has("safety") && (
              <div {...panel("safety")} hidden={section !== "safety"}>
                {paged ? (
                  <SafetyLines key={selected.id} industryId={selected.id} name={selected.name} isOwner={isOwner}
                    onDirtyChange={setSafetyDirty} onSaved={(words) => { setNotice(words); refreshAll(); }} />
                ) : (
                  <section className="wiz-section">
                    <div className="wiz-section-head">
                      <div>
                        <h3>Safety lines</h3>
                        <p>What the AI receptionist never says or does in this industry. Only a Zella Voice owner changes them, with legal review for regulated industries.</p>
                      </div>
                      <Pill tone="neutral">Read only</Pill>
                    </div>
                    {Array.isArray(selected.safetyLines) && selected.safetyLines.length ? (
                      <ul className="ind-lines">{selected.safetyLines.map((line) => <li key={String(line)}>{String(line)}</li>)}</ul>
                    ) : (
                      <p className="op-muted">No safety lines are stored for this industry yet.</p>
                    )}
                    <p className="op-muted">Editing comes with industry versions.</p>
                  </section>
                )}
              </div>
            )}

            {visited.has("receptionist") && (
              <div {...panel("receptionist")} hidden={section !== "receptionist"}>
                <section className="wiz-section">
                  <div className="wiz-section-head">
                    <div>
                      <h3>AI receptionist defaults</h3>
                      <p>Starting wording for new businesses' AI receptionists. Each business can change its own greeting.</p>
                    </div>
                  </div>
                  <div className="owner-form-grid">
                    <label className="owner-field wiz-field-full">
                      <span>Default greeting</span>
                      <textarea
                        value={voice.greeting || ""}
                        onChange={(e) => setVoice("greeting", e.target.value)}
                        placeholder="Thank you for calling. How can I help you today?"
                      />
                    </label>
                    {VOICE_FIELDS.map(([key, label, placeholder]) => (
                      <label key={key} className="owner-field">
                        <span>{label}</span>
                        <input value={voice[key] || ""} placeholder={placeholder} onChange={(e) => setVoice(key, e.target.value)} />
                      </label>
                    ))}
                  </div>
                </section>
              </div>
            )}

            {/* the save state and every unsaved warning live here, sticky, so they are always in view (UX-5) */}
            {(DRAFT_TABS.includes(section) || unsaved || pendingId || pendingReload) && (
              <div className="wiz-footer ind-savebar" role="group" aria-label="Save">
                {warnings}
                <div className="ind-savebar-row">
                  <span className="op-muted" role="status">{saveWords(unsavedTabs)}</span>
                  <div className="wiz-footer-right">
                    <button
                      type="button"
                      className="owner-secondary-button"
                      onClick={() => setDraft(toDraft(selected))}
                      disabled={!dirty || saving}
                    >
                      Discard
                    </button>
                    <button type="button" className={DRAFT_TABS.includes(section) ? "owner-primary-button" : "owner-secondary-button"} onClick={save} disabled={!dirty || saving}>
                      {saving ? "Saving…" : "Save changes"}
                    </button>
                  </div>
                </div>
              </div>
            )}

            {confirm?.kind === "modules" && (
              <ReasonDialog
                title="Switch modules off for every business?"
                icon="toggle_off"
                danger
                confirmLabel="Switch off and save"
                onClose={() => setConfirm(null)}
                onConfirm={(reason) => send(confirm.losing.map((m) => m.id), reason)}
              >
                <p>Saving removes these modules at once from the businesses in {selected.name} that have them on:</p>
                <ul>
                  {confirm.losing.map((m) => <li key={m.id}><strong>{businessWord(m.businesses)}</strong> lose {m.name}</li>)}
                </ul>
                <p>Their data stays. Switching a module back on gives it back to them.</p>
              </ReasonDialog>
            )}
            {confirm?.kind === "sensitive" && (
              <ReasonDialog
                title={confirm.sensitive ? `Make ${selected.name} sensitive?` : `Turn off sensitive for ${selected.name}?`}
                icon={confirm.sensitive ? "lock" : "lock_open"}
                danger={!confirm.sensitive}
                word={confirm.sensitive ? undefined : "TURN OFF"}
                confirmLabel={confirm.sensitive ? "Make sensitive" : "Turn off"}
                onClose={() => setConfirm(null)}
                onConfirm={(reason) => setSensitive(confirm.sensitive, reason)}
              >
                {confirm.sensitive
                  ? <p>Staff in the {businessWord(selected.businessCount)} in {selected.name} will no longer see call transcripts.</p>
                  : <p>Staff in the {businessWord(selected.businessCount)} in {selected.name} may then read call transcripts, where each owner allows it. Only do this after checking the industry handles no private health, legal or financial details.</p>}
              </ReasonDialog>
            )}
            {confirm?.kind === "active" && (
              <ReasonDialog
                title={confirm.active ? `Reactivate ${selected.name}?` : `Deactivate ${selected.name}?`}
                icon={confirm.active ? "toggle_on" : "toggle_off"}
                danger={!confirm.active}
                confirmLabel={confirm.active ? "Reactivate" : "Deactivate"}
                onClose={() => setConfirm(null)}
                onConfirm={(reason) => setActive(confirm.active, reason)}
              >
                {confirm.active
                  ? <p>{selected.name} will be offered again when a business is created.</p>
                  : <p>{selected.name} won't be offered when a business is created. The {businessWord(selected.businessCount)} already in it keep working as they are, with their modules and words.</p>}
              </ReasonDialog>
            )}
          </section>
        ) : selectedId ? (
          <section className="sp-preview ind-detail" role="region" aria-labelledby="ind-title">
            <header className="ind-detail-head">
              {!wide && <button type="button" className="op-back" onClick={back}><Icon name="arrow_back" size="sm" />Back to industries</button>}
              <h2 id="ind-title" tabIndex={-1} ref={titleRef}>{rows.find((r) => r.id === selectedId)?.name ?? "Industry"}</h2>
            </header>
            <div className="owner-empty-state" role="alert">
              <strong>{loading ? "Loading its settings…" : "Its settings didn't load"}</strong>
              <p>Nothing was changed.</p>
              {!loading && <button type="button" className="owner-secondary-button" onClick={retry}>Try again</button>}
            </div>
          </section>
        ) : wide && state === "ready" ? (
          <section className="sp-preview sp-preview-empty" aria-label="Industry">
            <p className="sp-preview-msg">Choose an industry to see its defaults.</p>
          </section>
        ) : null}
      </div>
    </section>
  );
}
