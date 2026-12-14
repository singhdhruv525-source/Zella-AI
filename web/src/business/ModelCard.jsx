import { useState } from "react";
import { supabase } from "../supabase";
import { Banner, Card, Field, LoadState, Pill, SaveBar, useAsync, useForm } from "../settings/SettingsKit";
import { modelError, modelRows, modelStatus, providerName } from "./aiModel";

// The business's own AI model, on the admin business page (AI receptionist tab). Owner, 14 Dec 2026 (D-295): each
// business can have its own model, chosen from the admin dashboard. Only models on the allowed list whose latest test
// calls passed can be chosen, and only a Zella Voice owner saves (sql/zella_business_ai_model.sql decides both and
// audits every save); other admins see it read only. The next call uses the saved model.

function Editor({ businessId, data, onSaved }) {
  const form = useForm({ model: data.chosen ?? "", reason: "" });
  // what the server answered to the last save, so the status line says what calls use now without a reload
  const [now, setNow] = useState(data);
  const v = form.values;
  const rows = modelRows(data);
  const canEdit = data.can_edit === true;
  const reasonShort = v.reason.trim().length < 3;

  async function save() {
    await form.save(async (values) => {
      const { data: res, error } = await supabase.rpc("zella_business_model_save", {
        p_business_id: businessId, p_model: values.model || null, p_reason: values.reason.trim(),
      });
      if (error) throw new Error(modelError(error));
      setNow((d) => ({ ...d, chosen: res?.chosen ?? null, chosen_in_use: res?.chosen != null && res?.effective === res?.chosen }));
      onSaved?.();
      return { model: res?.chosen ?? "", reason: "" };
    }, "Saved and recorded in Activity. The next call uses it; calls in progress keep their model.");
  }

  return (
    <Card title="AI model" sub="The model this business's receptionist thinks with. Only models whose latest test calls passed can be chosen.">
      <p className="zs-muted">Provider: <b>{providerName(data)}</b>, through Vapi on calls. Each model is shown by its name in the approved list.</p>
      <Banner tone={now.chosen && !now.chosen_in_use ? "warn" : ""}><span role="status">{modelStatus(now)}</span></Banner>
      <div className="zs-choice" role="radiogroup" aria-label="AI model">
        {rows.map((r) => (
          <label key={r.value || "default"} className={`zs-option ${v.model === r.value ? "on" : ""}`} aria-disabled={!r.selectable || !canEdit}>
            <input type="radio" name={`model-${businessId}`} value={r.value} checked={v.model === r.value}
              disabled={!canEdit || !r.selectable} onChange={() => form.setValues((f) => ({ ...f, model: r.value }))} />
            <span><b>{r.label}</b>{r.note && <small>{r.note}</small>}</span>
            <Pill tone={r.tone === "neutral" ? "" : r.tone}>{r.badge}</Pill>
          </label>
        ))}
      </div>
      {rows.length === 1 && <p className="zs-muted">No other models are on the allowed list yet. Add one and run its test calls under AI and phone.</p>}
      {canEdit ? (
        <>
          <Field label="Reason" hint="Recorded with the change in Activity.">
            <input value={v.reason} maxLength={300} onChange={form.set("reason")} />
          </Field>
          <SaveBar form={form} onSave={save} disabled={reasonShort} label="Save model" />
        </>
      ) : <Banner>Only a Zella Voice owner can change a business's AI model.</Banner>}
    </Card>
  );
}

export function ModelCard({ businessId }) {
  const state = useAsync(async () => {
    const { data, error } = await supabase.rpc("zella_business_model_get", { p_business_id: businessId });
    if (error) throw new Error(modelError(error));
    return data;
  }, [businessId]);
  return <LoadState state={state}>{(data) => <Editor key={data.updated_at ?? "default"} businessId={businessId} data={data} />}</LoadState>;
}
