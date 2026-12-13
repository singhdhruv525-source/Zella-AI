import { useCallback, useEffect, useId, useState } from "react";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { humanize } from "./copy/labels";
import { friendlyError } from "./admin/adminOps";
import { Button } from "@/components/ui/button";
import { Switch } from "@/components/ui/switch";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";

// Admin control over one business's CRM, in the kit's parts (owner-approved mock-up KitBusinessTabs2.jsx,
// Configuration): which of its industry's modules it has, and which of its industry record types (tables, recalls,
// vehicles ...) are switched on. Module dependencies are checked by the server; switching a record type off hides it in
// the business's CRM and keeps its records.

// Fallback only: the server sends each module's `requires` (module_deps.ts, CFG-02); an older server doesn't.
const NEEDS = { "ai-receptionist": ["calls"], "ai-appointments": ["calendar"], "ai-follow-up": ["automations"], "ai-sales": ["calls"], "ai-support": ["calls"] };

// One switch row: the whole row is the switch's label, so it is at least 44px to touch (UX-19); the line under the name
// describes the switch.
function SwitchRow({ id, icon, name, line, tip, on, disabled, onChange, badge }) {
  return (
    <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:py-2 tw:first:pt-0 tw:last:pb-0" title={tip || undefined}>
      {icon && <span className="tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]" aria-hidden="true"><Icon name={icon} size="sm" /></span>}
      <label htmlFor={id} className={cn("tw:min-w-0 tw:flex-1", !disabled && "tw:cursor-pointer")}>
        <span className="tw:block tw:font-medium tw:text-foreground">{name}</span>
        {line && <span id={`${id}-line`} className="tw:block tw:text-sm tw:text-muted-foreground">{line}</span>}
      </label>
      {badge}
      <Switch id={id} checked={on} disabled={disabled} onCheckedChange={onChange} aria-describedby={line ? `${id}-line` : undefined} />
    </div>
  );
}

// Discard and Save, only while there is something to save; a save that ran says so in words (UX-2)
function SaveBar({ dirty, saving, onDiscard, onSave, label, error, notice }) {
  return (
    <>
      {error && <p role="alert" className="tw:m-0 tw:mt-3 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
      {notice && <p role="status" className="tw:m-0 tw:mt-3 tw:text-sm tw:text-[var(--zella-success)]">{notice}</p>}
      {onSave && (
        <div className="tw:mt-3 tw:flex tw:flex-wrap tw:justify-end tw:gap-2 tw:border-t tw:pt-3">
          {dirty && <Button type="button" variant="outline" size="sm" disabled={saving} onClick={onDiscard}>Discard</Button>}
          <Button type="button" size="sm" disabled={!dirty || saving} onClick={onSave}>{saving ? "Saving…" : label}</Button>
        </div>
      )}
    </>
  );
}

// canEdit: the admin has businesses.manage. Without it the switches are read only and there is nothing to save (the
// server refuses the save anyway).
export function BusinessModulesCard({ businessId, modules, onSaved, canEdit = false }) {
  const base = useId();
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

  if (!modules.length) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No modules are offered for this industry. Add them in Industry configuration.</p>;
  return (
    <div>
      <div className="tw:flex tw:flex-col tw:divide-y">
        {modules.map((m) => {
          const needed = neededBy(m);
          const lacking = missing(m);
          return (
            <SwitchRow key={m.id} id={`${base}-${m.id}`} name={m.name} on={Boolean(draft[m.id])}
              line={needed.length && draft[m.id] ? `Needed by ${needed.map((n) => n.name).join(", ")}`
                : lacking.length && !draft[m.id] ? `Needs ${lacking.map(nameOf).join(" and ")}, which this industry doesn't offer`
                : ""}
              tip={m.description || ""}
              disabled={!canEdit || saving || (draft[m.id] && needed.length > 0) || (!draft[m.id] && lacking.length > 0)} onChange={(on) => toggle(m, on)} />
          );
        })}
      </div>
      <SaveBar dirty={dirty} saving={saving} label="Save modules" error={error} notice={notice}
        onDiscard={() => setDraft(Object.fromEntries(modules.map((m) => [m.id, m.enabled])))}
        onSave={canEdit && modules.length > 0 ? save : null} />
    </div>
  );
}

export function BusinessRecordsCard({ businessId, canEdit = false }) {
  const base = useId();
  const [data, setData] = useState(null);
  const [draft, setDraft] = useState({});
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  // a reload that failed after a good one: what shows may be out of date, so it isn't editable (CodeAnt on #816)
  const [stale, setStale] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const d = await callOwnerFunction("business_records_get", { businessId });
      setData(d);
      setStale(false);
      setDraft(Object.fromEntries(d.types.map((t) => [t.key, t.enabled])));
    } catch (err) {
      setError(friendlyError(err));
      setStale(true);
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
    if (stale) return;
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

  if (loading && !data) return <StateView state="loading" rows={2} />;
  // the first read failed: an error with Try again, never an empty list (UX-1)
  if (!data) return <StateView state="error" title="Record types didn't load" detail={error || "Nothing was changed. Try again."} onRetry={load} retrying={loading} />;
  return (
    <div>
      {stale && <p role="alert" className="tw:m-0 tw:mb-3 tw:text-sm tw:text-[var(--zella-danger)]">The latest record types didn't load, so changes are off until they do. <Button type="button" variant="outline" size="sm" onClick={load} disabled={loading}>Try again</Button></p>}
      {!data.types.length && (
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground">
          {data.presetPending
            ? canEdit
              ? <>Record types haven't been added yet. They're added when the business first opens its CRM, or now:{" "}
                <Button type="button" variant="outline" size="sm" disabled={saving || stale} onClick={applyPreset}>{saving ? "Adding…" : "Add the industry's record types"}</Button></>
              : "Record types haven't been added yet. They're added when the business first opens its CRM."
            : ["testing", "ready", "active", "paused"].includes(data.status)
              ? "This business's industry has no record types."
              : "Record types are added when setup is finished."}
        </div>
      )}
      <div className="tw:flex tw:flex-col tw:divide-y">
        {data.types.map((t) => (
          <SwitchRow key={t.key} id={`${base}-${t.key}`} icon={t.icon || "folder"} name={t.plural} on={Boolean(draft[t.key])}
            line={`${t.records} record${t.records === 1 ? "" : "s"}${!draft[t.key] && t.records ? ", kept while hidden" : ""}`}
            badge={t.preset_key ? <StatusBadge tone="neutral">{humanize(t.preset_key)}</StatusBadge> : null}
            disabled={!canEdit || saving || stale} onChange={(on) => setDraft({ ...draft, [t.key]: on })} />
        ))}
      </div>
      <SaveBar dirty={dirty && !stale} saving={saving} label="Save record types" error={error} notice={notice}
        onDiscard={() => setDraft(Object.fromEntries(data.types.map((t) => [t.key, t.enabled])))}
        onSave={canEdit && data.types.length > 0 ? save : null} />
    </div>
  );
}
