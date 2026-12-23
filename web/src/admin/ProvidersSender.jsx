// The platform's sender number (Telnyx, the phone carrier) and sender address (Resend, the email service), moved here
// from Messaging (owner, 20 Dec 2026: "Five tabs", sender settings on the Providers page). Only a Zella Voice owner
// changes them, with a reason of 10 to 500 characters, recorded with the value before and after: the database checks
// all of it again (sql/zella_sender_setting_rules.sql, zella_admin_sender_setting_save, through platform_setting_save).
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { callOwnerFunction } from "../wizard/api";
import { senderCheck } from "./messaging/messagingKit.js";
import { EmptyValue } from "./adminOps.jsx";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const WORDS = {
  sms_from_number: { title: "Sender number", what: "The number texts come from when a business has no number of its own.", label: "New number", hint: "With its country code, like +15551234567" },
  email_from_address: { title: "Sender address", what: "The address emails come from when a business has no address of its own.", label: "New address", hint: "Like support@example.com" },
};

export function SenderCard({ settingKey, settings, onSaved }) {
  const w = WORDS[settingKey];
  const row = (settings?.settings ?? []).find((s) => s.key === settingKey);
  const now = row && typeof row.value === "string" && row.value ? row.value : "";
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState("");
  const [reason, setReason] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState("");
  if (!w) return null;
  const canEdit = settings?.canEdit === true;
  async function save() {
    const problem = senderCheck(settingKey, value, reason);
    setError(problem);
    if (problem) return;
    setBusy(true);
    try {
      const r = await callOwnerFunction("platform_setting_save", { key: settingKey, value: value.trim(), reason: reason.trim() });
      setSaid(r?.changed === false ? "Nothing changed: that is already the sender." : "Saved. The activity log keeps the old and new value and your reason.");
      setEditing(false); setValue(""); setReason("");
      onSaved?.();
    } catch (e) {
      setError(e?.message || "That didn't go through. Nothing was changed.");
    } finally { setBusy(false); }
  }
  return (
    <Card>
      <CardHeader><CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{w.title}</h2></CardTitle><CardDescription>{w.what}</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
        <div><span className="tw:text-muted-foreground">Now: </span>{!settings ? "Loading" : now || <EmptyValue />}</div>
        {said && <p role="status" className="tw:m-0">{said}</p>}
        {!canEdit ? <p className="tw:m-0 tw:text-muted-foreground">Only a Zella Voice owner changes it, with a reason.</p>
          : !editing ? <div><Button variant="outline" className={TAP} onClick={() => { setSaid(""); setEditing(true); }}>Change</Button></div> : (
            <>
              <div className="tw:grid tw:gap-2">
                <Label htmlFor={`snd-${settingKey}`}>{w.label}</Label>
                <Input id={`snd-${settingKey}`} className={TAP} value={value} placeholder={w.hint} onChange={(e) => setValue(e.target.value)} />
                <span className="tw:text-xs tw:text-muted-foreground">Leave it empty to clear it.</span>
              </div>
              <div className="tw:grid tw:gap-2">
                <Label htmlFor={`snd-why-${settingKey}`}>Reason</Label>
                <Textarea id={`snd-why-${settingKey}`} rows={2} value={reason} onChange={(e) => setReason(e.target.value)} aria-invalid={error ? true : undefined} />
                <span className="tw:text-xs tw:text-muted-foreground">10 to 500 characters. Kept in the activity log with the old and new value.</span>
              </div>
              {error && <p role="alert" className="tw:m-0 tw:text-[var(--zella-danger)]">{error}</p>}
              <div className="tw:flex tw:gap-2">
                <Button className={TAP} disabled={busy} onClick={save}>{busy ? "Saving" : "Save change"}</Button>
                <Button variant="ghost" className={TAP} disabled={busy} onClick={() => { setEditing(false); setError(""); }}>Cancel</Button>
              </div>
            </>
          )}
      </CardContent>
    </Card>
  );
}
