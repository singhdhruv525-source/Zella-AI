// Messaging, Overview: the period's texts and emails as the database counted them, what needs attention, and the
// senders (on the Providers page). Sent counts every message a provider accepted (honestNumbers.js sentCount), never only
// the delivered ones; a missing number reads "Not available", never 0.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { navigate } from "../../router";
import { offSentence, switchText } from "../../copy/liveSwitches";
import { formatDateTime } from "../../ownerFormat";
import { sentCount } from "../honestNumbers.js";
import { PERIODS, num, pct, rpc, since, useLoad } from "../adminOps";
import { H2, Stat } from "./parts.jsx";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const SENDERS = [["telnyx", "Telnyx, the phone carrier", "Sends and receives texts"], ["resend", "Resend, the email service", "Sends emails"]];

function health(rows, checksLive, key) {
  const h = rows?.find((r) => r.provider === key);
  if (!checksLive) return ["neutral", "Not checked"];
  if (!h) return ["neutral", "Never checked"];
  return h.ok ? ["success", "Working"] : ["danger", "Failing"];
}

export function OverviewTab({ onFailed }) {
  const [days, setDays] = useState(30);
  const data = useLoad(() => rpc("zella_admin_messaging_overview", { p_from: since(days), p_to: null }), [days]);
  const alerts = useLoad(() => rpc("zella_admin_messaging_alerts"), []);
  const o = data.data;
  const open = (a) => (a.link === "scheduler" ? navigate("/automations/infrastructure") : a.link === "providers" ? navigate("/providers") : navigate(a.link === "sms" || a.link === "email" ? "/messaging/delivery" : `/messaging/${a.link}`));
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-2">
        <div className="tw:grid tw:gap-1">
          <label htmlFor="mo-period" className="tw:text-sm tw:text-muted-foreground">Period</label>
          <NativeSelect id="mo-period" value={String(days)} onChange={(e) => setDays(Number(e.target.value))}>
            {PERIODS.map(([d, l]) => <NativeSelectOption key={d} value={String(d)}>{l}</NativeSelectOption>)}
          </NativeSelect>
        </div>
      </div>
      {data.error ? <StateView state={o ? "stale" : "error"} detail={`${data.error} Nothing was changed.`} onRetry={data.reload} />
        : !o ? <StateView state="loading" /> : (
          <>
            {(!o.live.sms || !o.live.email) && (() => {
              // only the channel that is off is described as not sent; the other is said to be live (UI-21)
              const off = [!o.live.sms && "sms_live", !o.live.email && "email_live"].filter(Boolean);
              const both = off.length > 1, texts = off[0] === "sms_live";
              return (
                <Alert><Icon name="science" size="sm" />
                  <AlertTitle>{both ? "Texts and emails are in test mode" : switchText(off[0], false)}</AlertTitle>
                  <AlertDescription>{both
                    ? `${offSentence(off)} Each text and email is checked and recorded as a test run, and none reaches a customer. Turning them on is on AI and phone, Switches, by two Zella Voice owners.`
                    : `Each ${texts ? "text" : "email"} is recorded as a test run and doesn't reach a customer. ${texts ? "Emails" : "Texts"} are live.`}</AlertDescription>
                </Alert>
              );
            })()}
            <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
              <Stat label="Sent" value={num(sentCount(o.sms))} note={`Texts. ${o.sms_delivery_rate == null ? "No delivery rate yet" : `Delivery rate ${pct(o.sms_delivery_rate)}`}`} />
              <Stat label="Sent" value={num(sentCount(o.email))} note="Emails" />
              <Stat label="Failed" value={num((o.sms.failed ?? 0) + (o.email.failed ?? 0))} note={`${num(o.sms.failed)} texts, ${num(o.email.failed)} emails`} tone={o.sms.failed || o.email.failed ? "danger" : null} />
              <Stat label="Waiting to send" value={num((o.waiting.reminders_due ?? 0) + (o.waiting.followups_due ?? 0))} note="Reminders and follow ups due now" tone={o.waiting.reminders_due || o.waiting.followups_due ? "warning" : null} />
            </div>
            <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
              <Stat label="Received" value={num((o.sms.inbound ?? 0) + (o.email.inbound ?? 0))} note="Texts and emails from customers" />
              <Stat label="Blocked" value={num((o.sms.blocked ?? 0) + (o.email.blocked ?? 0))} note="Consent, opt outs or spam" />
              <Stat label="Test runs" value={num((o.sms.test_mode ?? 0) + (o.email.test_mode ?? 0))} note="Recorded while sending is off" />
              <Stat label="Bounced or complained" value={num((o.email_events["email.bounced"] ?? 0) + (o.email_events.bounced ?? 0) + (o.email_events["email.complained"] ?? 0) + (o.email_events.complained ?? 0))} note="Emails" />
            </div>
            {(o.sms.failed > 0 || o.email.failed > 0) && (
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                {o.sms.failed > 0 && <Button variant="outline" className={TAP} onClick={() => onFailed("sms")}>See failed texts</Button>}
                {o.email.failed > 0 && <Button variant="outline" className={TAP} onClick={() => onFailed("email")}>See failed emails</Button>}
              </div>
            )}
          </>
        )}
      <Card>
        <CardHeader><H2>Needs attention</H2><CardDescription>Failures and anything stuck, across every business.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
          {alerts.error && !alerts.data ? <StateView state="error" detail={`${alerts.error} Nothing was changed.`} onRetry={alerts.reload} />
            : !alerts.data ? <StateView state="loading" rows={2} />
              : !alerts.data.length ? <p className="tw:m-0 tw:text-muted-foreground">Nothing needs attention.</p>
                : alerts.data.map((a, i) => (
                  <div key={a.alert_id ?? `${a.kind ?? a.title}-${i}`} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3">
                    <div className="tw:min-w-0">
                      <div className="tw:flex tw:items-center tw:gap-2 tw:font-medium">{a.title}<StatusBadge tone={a.severity === "urgent" ? "danger" : "warning"}>{a.severity === "urgent" ? "Urgent" : "Warning"}</StatusBadge></div>
                      <div className="tw:text-muted-foreground">{a.detail}</div>
                      {a.at && <div className="tw:text-xs tw:text-muted-foreground">{formatDateTime(a.at)}</div>}
                    </div>
                    {a.link && <Button variant="outline" size="sm" className={TAP} onClick={() => open(a)}>Open</Button>}
                  </div>
                ))}
        </CardContent>
      </Card>
      <Card>
        <CardHeader>
          <H2>Senders</H2>
          <CardDescription>The sender number and address, and each service's health, are on the Providers page. Health is checked only while provider checks are on.</CardDescription>
          <CardAction><Button variant="outline" size="sm" className={TAP} onClick={() => navigate("/providers")}>Open Providers</Button></CardAction>
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
          {SENDERS.map(([key, name, role]) => {
            const [tone, word] = o ? health(o.providers, o.checks_live, key) : ["neutral", "Loading"];
            return (
              <div key={key} className="tw:flex tw:items-center tw:justify-between tw:gap-2">
                <span><span className="tw:font-medium">{name}</span> <span className="tw:text-muted-foreground">{role}</span></span>
                <StatusBadge tone={tone}>{word}</StatusBadge>
              </div>
            );
          })}
        </CardContent>
      </Card>
    </div>
  );
}
