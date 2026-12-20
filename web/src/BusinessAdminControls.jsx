import { useCallback, useEffect, useState } from "react";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Pill } from "./business/shared";
import { Button } from "@/components/ui/button";
import { Switch as KitSwitch } from "@/components/ui/switch";
import { Icon } from "./BusinessUI";
import { humanize } from "./copy/labels";
import { friendlyError } from "./admin/adminOps";

// Admin control over one business's CRM: which of its industry's modules it has, and which of its industry record
// types (tables, recalls, vehicles ...) are switched on. Module dependencies are checked by the server; switching a
// record type off hides it in the business's CRM and keeps its records.

// Fallback only: the server sends each module's `requires` (module_deps.ts, CFG-02); an older server doesn't.
const NEEDS = { "ai-receptionist": ["calls"], "ai-appointments": ["calendar"], "ai-follow-up": ["automations"], "ai-sales": ["calls"], "ai-support": ["calls"] };

function Switch({ on, label, disabled, onChange }) {
  return <KitSwitch checked={on} aria-label={label} disabled={disabled} onCheckedChange={onChange} />;
}

const LIST = "tw:m-0 tw:flex tw:flex-col tw:divide-y tw:divide-border";
const ROW = "tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:py-2";
const EMPTY = "tw:rounded-[var(--zella-radius-control)] tw:border tw:border-dashed tw:border-border tw:px-4 tw:py-6 tw:text-center tw:text-sm tw:text-muted-foreground";
const ERROR = "tw:mt-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:px-3 tw:py-2 tw:text-sm";
const NOTICE = "tw:mt-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:px-3 tw:py-2 tw:text-sm";
const ACTIONS = "tw:mt-3 tw:flex tw:justify-end tw:gap-2";
const TAP = "tw:pointer-coarse:min-h-[var(--zella-tap-min)]";

// canEdit: the admin has businesses.manage. Without it the switches are read only and there is nothing to save (the
// server refuses the save anyway).
export function BusinessModulesCard({ businessId, modules, onSaved, canEdit = false }) {
  const [draft, setDraft] = useState(() => Object.fromEntries(modules.map((m) => [m.id, m.enabled])));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const dirty = modules.some((m) => draft[m.id] !== m.enabled);
  const bySlug = Object.fromEntries(modules.map((m) => [m.slug, m]));
  const needsOf = (slug) => bySlug[slug]?.requires ?? NEEDS[slug] ?? [];
  // A module whose dependency this industry doesn't offer can't be switched on (the server refuses it too).
  const missing = (m) => needsOf(m.slug).filter((dep) => !bySlug[dep]);
  const nameOf = (slug) => slug.replace(/[-_]+/g, " ").replace(/^./, (c) => c.toUpperCase());

  // Turning a module on turns on what it needs; turning one off is refused while another needs it.
  function toggle(m, on) {
    const next = { ...draft, [m.id]: on };
    if (on) {
      const stack = [m.slug];
      while (stack.length) for (const dep of needsOf(stack.pop())) if (bySlug[dep] && !next[bySlug[dep].id]) { next[bySlug[dep].id] = true; stack.push(dep); }
    }
    setDraft(next);
  }
  const neededBy = (m) => modules.filter((o) => draft[o.id] && needsOf(o.slug).includes(m.slug));

  async function save() {
    setSaving(true);
    setError("");
    setNotice("");
    try {
      await callOwnerFunction("setup_save_modules", { businessId, enabledModuleIds: modules.filter((m) => draft[m.id]).map((m) => m.id), advance: false });
      setNotice("Modules saved. The business sees the change the next time its CRM loads.");
      await onSaved?.();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="zv">
      {!modules.length && <div className={EMPTY}>No modules are offered for this industry. Add them in Industry configuration.</div>}
      <div className={LIST}>
        {modules.map((m) => {
          const needed = neededBy(m);
          const lacking = missing(m);
          return (
            <div key={m.id} className={ROW}>
              <div className="tw:min-w-0 tw:flex-1">
                <strong className="tw:block tw:font-medium">{m.name}</strong>
                <small className="tw:text-sm tw:text-muted-foreground">{needed.length && draft[m.id] ? `Needed by ${needed.map((n) => n.name).join(", ")}`
                  : lacking.length && !draft[m.id] ? `Needs ${lacking.map(nameOf).join(" and ")}, which this industry doesn't offer`
                  : m.description || m.slug}</small>
              </div>
              <Switch on={Boolean(draft[m.id])} label={m.name} disabled={!canEdit || saving || (draft[m.id] && needed.length > 0) || (!draft[m.id] && lacking.length > 0)} onChange={(on) => toggle(m, on)} />
            </div>
          );
        })}
      </div>
      {error && <div className={ERROR} role="alert">{error}</div>}
      {notice && <div className={NOTICE} role="status">{notice}</div>}
      {canEdit && modules.length > 0 && (
        <div className={ACTIONS}>
          <Button type="button" variant="ghost" className={TAP} disabled={!dirty || saving} onClick={() => setDraft(Object.fromEntries(modules.map((m) => [m.id, m.enabled])))}>Discard</Button>
          <Button type="button" className={TAP} disabled={!dirty || saving} onClick={save}>{saving ? "Saving…" : "Save modules"}</Button>
        </div>
      )}
    </div>
  );
}

export function BusinessRecordsCard({ businessId, canEdit = false }) {
  const [data, setData] = useState(null);
  const [draft, setDraft] = useState({});
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const d = await callOwnerFunction("business_records_get", { businessId });
      setData(d);
      setDraft(Object.fromEntries(d.types.map((t) => [t.key, t.enabled])));
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setLoading(false);
    }
  }, [businessId]);

  useEffect(() => { load(); }, [load]);

  const dirty = data?.types.some((t) => draft[t.key] !== t.enabled);

  async function applyPreset() {
    setSaving(true);
    setError("");
    setNotice("");
    try {
      await callOwnerFunction("business_records_save", { businessId, applyPreset: true });
      setNotice("The industry's record types were added.");
      await load();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setSaving(false);
    }
  }

  async function save() {
    setSaving(true);
    setError("");
    setNotice("");
    try {
      const r = await callOwnerFunction("business_records_save", { businessId, enabled: draft });
      setNotice(r.changes.length ? `${r.changes.length} record type${r.changes.length === 1 ? "" : "s"} updated.` : "Nothing changed.");
      await load();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setSaving(false);
    }
  }

  if (loading && !data) return <div className={EMPTY}>Loading record types…</div>;
  return (
    <div className="zv">
      {error && <div className={ERROR} role="alert">{error}</div>}
      {data && !data.types.length && (
        <div className={EMPTY}>
          {data.presetPending
            ? canEdit
              ? <>Record types haven't been added yet. They're added when the business first opens its CRM, or now:{" "}
                <Button type="button" variant="outline" size="sm" className={TAP} disabled={saving} onClick={applyPreset}>{saving ? "Adding…" : "Add the industry's record types"}</Button></>
              : "Record types haven't been added yet. They're added when the business first opens its CRM."
            : ["testing", "ready", "active", "paused"].includes(data.status)
              ? "This business's industry has no record types."
              : "Record types are added when setup is finished."}
        </div>
      )}
      <div className={LIST}>
        {(data?.types ?? []).map((t) => (
          <div key={t.key} className={ROW}>
            <span className="tw:text-muted-foreground"><Icon name={t.icon || "folder"} /></span>
            <div className="tw:min-w-0 tw:flex-1">
              <strong className="tw:block tw:font-medium">{t.plural}</strong>
              <small className="tw:text-sm tw:text-muted-foreground">{t.records} record{t.records === 1 ? "" : "s"}{!draft[t.key] && t.records ? ", kept while hidden" : ""}</small>
            </div>
            {t.preset_key && <Pill>{humanize(t.preset_key)}</Pill>}
            <Switch on={Boolean(draft[t.key])} label={t.plural} disabled={!canEdit || saving} onChange={(on) => setDraft({ ...draft, [t.key]: on })} />
          </div>
        ))}
      </div>
      {notice && <div className={NOTICE} role="status">{notice}</div>}
      {canEdit && data?.types.length > 0 && (
        <div className={ACTIONS}>
          <Button type="button" variant="ghost" className={TAP} disabled={!dirty || saving} onClick={() => setDraft(Object.fromEntries(data.types.map((t) => [t.key, t.enabled])))}>Discard</Button>
          <Button type="button" className={TAP} disabled={!dirty || saving} onClick={save}>{saving ? "Saving…" : "Save record types"}</Button>
        </div>
      )}
    </div>
  );
}
