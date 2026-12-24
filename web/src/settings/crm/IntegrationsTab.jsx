// Settings, Integrations: the connected services as the UI Kit's cards. Signing in to one, and turning it off, is on its own page, where the provider also sends the person back.
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { useLoad } from "../../BusinessShared";
import { supabase } from "../../supabase";
import { TINT } from "../../tasks/taskLook";
import { H, MUTED, NOTE, Status } from "./parts";
import { ask, read } from "./settingsApi";

const CAL = "settings/calendar/connections", MAIL = "settings/messages/business-email", MORE = "settings/integrations/available", TEAM = "settings/help/tickets";
const row = (status, note) => ({ status, note });
// each service's own answer: connected, needs attention, or not connected. A read that failed is said, never shown as "not connected"
export function serviceRows({ calendars, mail, google, other, orders }) {
  const cal = (p) => { const c = calendars.find((x) => x.provider === p); return !c ? row("off") : row(c.status === "active" ? "on" : "bad", c.account_email); }, box = (p) => (mail?.route === "mailbox" && mail.mailbox_provider === p ? row(mail.mailbox_status === "connected" ? "on" : "bad", mail.mailbox_account) : row("off"));
  const find = (...names) => { const x = other.find((r) => names.some((n) => (r.provider ?? "").toLowerCase().includes(n)) && r.status !== "disconnected"); return !x ? row("off") : row(x.status === "active" ? "on" : x.status === "inactive" ? "paused" : "bad", x.account_email); };
  return [
    ["Google Calendar", "calendar_month", "info", "Two way appointment sync", cal("google"), CAL], ["Outlook Calendar", "event", "info", "Two way appointment sync", cal("outlook"), CAL],
    ["Gmail", "mail", "brand", "Send customer email from your address", box("gmail"), MAIL], ["Outlook", "forward_to_inbox", "info", "Send customer email from your address", box("outlook"), MAIL],
    ["Google Ads", "ads_click", "warning", "Import leads from lead forms", google?.has_key && google.enabled ? row("on", google.last_lead_at || google.test_received_at ? `${google.leads_30d ?? 0} leads in 30 days` : "Waiting for the first lead") : row("off"), MORE],
    ["Facebook and Instagram", "campaign", "success", "Import leads and messages", find("meta", "facebook", "instagram"), MORE, TEAM],
    ["WhatsApp", "chat", "success", "Customer messages in your inbox", find("whatsapp"), MORE, TEAM],
    orders && ["Shopify", "storefront", "warning", "Order status for callers", find("shopify"), MORE],
  ].filter(Boolean);
}
const SHOW = { on: ["success", "Connected"], bad: ["warning", "Action required"], paused: [null, "Paused"], off: [null, "Not connected"] };

export function IntegrationsTab({ ctx }) {
  const id = ctx.w.id, load = useLoad(async () => {
    const [calendars, mail, google, other, caps] = await Promise.all([read(supabase.from("calendar_connections").select("provider, status, account_email").eq("business_id", id).neq("status", "disconnected")), ask("zella_business_email_status", { p_business_id: id }), ask("zella_google_lead_status", { p_business_id: id }), read(supabase.from("integrations").select("provider, status, account_email").eq("business_id", id)), ask("zella_capabilities", { p_business_id: id })]);
    return serviceRows({ calendars, mail, google, other, orders: Boolean(caps?.orders && caps.orders.state !== "unsupported") });
  }, [id]);
  if (!load.data) return load.error ? <StateView state="error" title="Integrations didn't load" detail={load.error} onRetry={load.reload} retrying={load.loading} /> : <StateView state="loading" rows={5} />;
  return <>{load.error && <Notice tone="warning" icon="history" role="alert" title="Showing the last status we loaded" action={<Button type="button" variant="outline" className={H} onClick={load.reload}>Try again</Button>}>{load.error}</Notice>}
    <div className="tw:grid tw:gap-6 tw:md:grid-cols-2 tw:xl:grid-cols-3">{load.data.map(([name, icon, tint, what, now, to, ask2]) => { const off = now.status === "off", [t, said] = SHOW[now.status], go = off && ask2 ? ask2 : to, verb = !off ? "Manage" : ask2 ? "Request" : "Connect"; return <Card key={name} className="tw:gap-4 tw:pb-0"><CardHeader className="tw:flex tw:items-start tw:justify-between tw:gap-3"><span aria-hidden="true" className={cn("tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-xl", TINT[tint])}><Icon name={icon} /></span><Status tint={t}>{said}</Status></CardHeader>
      <CardContent className="tw:flex-1"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{name}</h2><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>{what}</p></CardContent>
      <div className="tw:flex tw:min-h-19 tw:items-center tw:justify-between tw:gap-3 tw:rounded-b-xl tw:border-t tw:border-border tw:bg-muted tw:px-6"><span className={cn(NOTE, "tw:min-w-0 tw:truncate")}>{off && ask2 ? "Connected by Zella Voice" : now.note}</span><Button type="button" variant={off ? "outline" : "ghost"} className={cn(H, !off && "tw:-me-3 tw:px-3")} aria-label={`${verb} ${name}`} onClick={() => ctx.onGo(go)}>{verb}</Button></div></Card>; })}</div></>;
}
