import { useId, useState } from "react";
import { supabase } from "../supabase";
import { useAsync, useForm } from "../settings/SettingsKit";
import { PanelCard, PanelLoad, PanelNote, PanelSaveBar } from "@/components/zv/SettingsParts.jsx";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";
import { languageError, languageNames, planMessage, planRefusal, planSummary } from "./languagePlan";

// The receptionist's languages on the admin business page (AI receptionist tab). Only Zella Voice admins change them
// (sql/zella_admin_languages.sql: zella_business_language_save needs businesses.manage, or the zella_owner and
// super_admin roles), within the business's plan; owners see them read only in Settings > Languages. Every save is
// audited by the database. onSaved lets the page reload the voice list, which follows the languages.

const FIELD = "tw:h-[var(--zella-tap-min)] tw:w-full tw:rounded-[var(--zella-radius-control)] tw:border tw:border-input tw:bg-background tw:px-3 tw:text-sm tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:disabled:opacity-50";

function Editor({ businessId, data, onSaved }) {
  const ids = { main: useId(), greeting: useId(), hint: useId() };
  const form = useForm({ primary: data.primary, extras: data.extras ?? [], greeting: data.greeting ?? "" });
  const v = form.values;
  const catalog = data.catalog ?? [];
  const plan = data.plan ?? null;
  const canEdit = data.can_edit === true;
  // a save the server accepted is within the plan, so the over the plan warning goes with it
  const [withinPlan, setWithinPlan] = useState(data.within_plan !== false);
  const refusal = planRefusal(plan, v.primary, v.extras, catalog);
  // what a chip would add, checked against the plan before it is offered
  const blocked = (code) => planRefusal(plan, v.primary, [...v.extras, code], catalog);
  const toggle = (code) => form.setValues((f) => ({
    ...f, extras: f.extras.includes(code) ? f.extras.filter((c) => c !== code) : f.extras.length >= 3 ? f.extras : [...f.extras, code],
  }));

  async function save() {
    await form.save(async (values) => {
      const extras = values.extras.filter((c) => c !== values.primary);
      const { error } = await supabase.rpc("zella_business_language_save", {
        p_business_id: businessId, p_primary: values.primary, p_extras: extras, p_greeting: values.greeting.trim() || null,
      });
      if (error) throw new Error(languageError(error, plan));
      setWithinPlan(true);
      onSaved?.();
      return { extras, greeting: values.greeting.trim() };
    }, "Saved and recorded in the audit log. Calls use it once the phone line's settings are updated. A saved voice that doesn't speak these languages is replaced by the Zella Voice default.");
  }

  return (
    <PanelCard title="Languages" sub="The language the AI receptionist answers in, and up to three it switches to when a caller speaks them. Only the Zella Voice team changes these; the owner sees them in Settings.">
      <PanelNote tone={plan?.source === "none" ? "warn" : "info"}>{planSummary(plan)}</PanelNote>
      {!withinPlan && <PanelNote tone="warn">The saved languages are more than the plan includes. {planMessage(plan)}</PanelNote>}
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-2">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-2">
          <label htmlFor={ids.main} className="tw:text-sm tw:font-medium">Main language</label>
          <select id={ids.main} className={FIELD} value={v.primary} disabled={!canEdit} onChange={(e) => { const primary = e.target.value; form.setValues((f) => ({ ...f, primary, extras: f.extras.filter((c) => c !== primary) })); }}>
            {catalog.map((l) => <option key={l.code} value={l.code}>{l.label}</option>)}
          </select>
        </div>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-2">
          <label htmlFor={ids.greeting} className="tw:text-sm tw:font-medium">Greeting (optional)</label>
          <Input id={ids.greeting} value={v.greeting} maxLength={200} disabled={!canEdit} onChange={form.set("greeting")} aria-describedby={ids.hint} />
          <span id={ids.hint} className="tw:text-sm tw:text-muted-foreground">Empty uses the standard greeting for the main language. Write {"{name}"} for the business name.</span>
        </div>
      </div>
      <div className="tw:flex tw:flex-col tw:gap-2">
        <span className="tw:text-sm tw:font-medium">Other languages</span>
        <div className="tw:flex tw:flex-wrap tw:gap-2" role="group" aria-label="Other languages">
          {catalog.filter((l) => l.code !== v.primary).map((l) => {
            const on = v.extras.includes(l.code);
            const why = on ? null : blocked(l.code);
            return (
              <button type="button" key={l.code} aria-pressed={on} title={why ?? undefined}
                disabled={!canEdit || (!on && (v.extras.length >= 3 || Boolean(why)))} onClick={() => toggle(l.code)}
                className={cn("tw:inline-flex tw:h-8 tw:items-center tw:gap-1 tw:rounded-full tw:border tw:px-3 tw:text-sm tw:outline-none tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:disabled:opacity-50",
                  on ? "tw:border-primary tw:bg-primary tw:text-primary-foreground" : "tw:border-input tw:bg-background tw:text-foreground tw:hover:bg-accent")}>
                {on && <span aria-hidden="true">✓</span>}{l.label}
              </button>
            );
          })}
        </div>
      </div>
      {refusal && <PanelNote tone="warn">{refusal}</PanelNote>}
      {!refusal && plan?.allowance === 1 && canEdit && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{planMessage(plan)}</p>}
      {canEdit
        ? <PanelSaveBar form={form} onSave={save} disabled={Boolean(refusal)} />
        : <PanelNote>Now: {languageNames([v.primary, ...v.extras], catalog).join(", ")}. Changing languages needs permission to manage businesses.</PanelNote>}
    </PanelCard>
  );
}

export function LanguagesCard({ businessId, onSaved }) {
  const state = useAsync(async () => {
    const { data, error } = await supabase.rpc("zella_business_language_get", { p_business_id: businessId });
    if (error) throw new Error(languageError(error));
    return data;
  }, [businessId]);
  return <PanelLoad state={state} title="Languages" what="The languages">{(data) => <Editor key={data.updated_at ?? "new"} businessId={businessId} data={data} onSaved={onSaved} />}</PanelLoad>;
}
