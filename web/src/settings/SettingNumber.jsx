import { callOwnerFunction } from "../CreateBusinessWizard";
import { Card, SectionSaveBar, SettingRow, useForm } from "./SettingsKit";
import { isPlatformOwner } from "../lib/platformOwner.js";

const call = (action, payload) => callOwnerFunction(action, payload);

// One editable platform setting (owner only on the server).
export function SettingNumber({ me, keyName, label, current, hint }) {
  const form = useForm({ value: String(current ?? "") });
  const owner = isPlatformOwner(me);
  return (
    <Card>
      <SettingRow label={label} help={owner ? hint : [hint, "Only a Zella Voice owner can change this."].filter(Boolean).join(" ")} technical={<>Setting key <code>{keyName}</code></>}>
        <input className="zs-input zs-input-num" aria-label={label} value={form.values.value} onChange={form.set("value")} inputMode="numeric" disabled={!owner} />
      </SettingRow>
      {owner && <SectionSaveBar form={form} onSave={() => form.save(async (v) => { await call("platform_setting_save", { key: keyName, value: v.value }); })} />}
    </Card>
  );
}
