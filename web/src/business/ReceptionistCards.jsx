// AI receptionist tab: how calls are routed (UI-07) and what callers actually get (COM-03), from business_detail, in the
// kit's section cards. The page describes a test call; it never places one.
import { navigate } from "../router";
import { formatDateTime } from "../ownerFormat";
import { formatPhone } from "../lib/format.js";
import { humanize } from "../copy/labels";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { BodyState, Facts, Section } from "./kit";

// a value that couldn't be read (null) is "Not available", never "No" (UX-1)
const yesNo = (v) => (v === null || v === undefined ? "Not available" : v ? "Yes" : "No");
const phone = (n) => (n ? formatPhone(n) || n : "");

export function RoutingCard({ routing }) {
  if (!routing) return null;
  return (
    <Section id="bd-rc-routing" title="Call routing" description="Where a caller goes when they ask for a person, as the Voice page shows it."
      action={<Button type="button" variant="outline" size="sm" onClick={() => navigate("/ai-phone/receptionists")}>Open call routing</Button>}>
      <Facts rows={[
        ["Put callers through", yesNo(routing.transfer_enabled)],
        ["Transfer number", phone(routing.transfer_number)],
        ["Fallback number", phone(routing.fallback_number)],
        ["Route", humanize(routing.transfer_route)],
        ["Only during opening hours", yesNo(routing.transfer_open_hours_only)],
        ["Opening hours saved", yesNo(routing.has_hours)],
      ]} />
      <p className="tw:m-0 tw:mt-4 tw:text-sm tw:text-muted-foreground">To test: call the business's Zella Voice number, ask for a person, and check the call reaches the transfer number (or the fallback number when nobody answers).</p>
    </Section>
  );
}

export function CallersGetCard({ deliveries }) {
  if (!deliveries) return null;
  if (!deliveries.available) {
    return (
      <Section id="bd-rc-callers" flush title="What callers get">
        <BodyState state="error" title="What callers get didn't load" detail="This didn't load. Reload the page to try again. If it keeps happening, check Platform operations." />
      </Section>
    );
  }
  // the status facts only from a status read that answered (statusAvailable); otherwise they are unknown, never "no
  // call served yet". Older servers without the flag: a status object counts as answered.
  const statusOk = deliveries.statusAvailable ?? (deliveries.status != null);
  const st = statusOk ? deliveries.status ?? {} : {};
  const unknown = "Not known right now";
  const last = st.delivery?.last_served;
  const counts = deliveries.counts;
  return (
    <Section id="bd-rc-callers" title="What callers get" description="The AI receptionist settings calls were last given, compared with what the next call gets now.">
      <Facts rows={[
        ["Settings for the next call", !statusOk ? unknown : st.current_config_hash ? "Ready" : "Not ready yet"],
        ["Last call served", !statusOk ? unknown : last ? `${formatDateTime(last.at)}, ${last.is_current ? "same settings as now" : "older settings"}` : "No call served yet"],
        ["Published version", !statusOk ? unknown : st.version ? `${humanize(st.version.sync_status ?? "saved")}, ${formatDateTime(st.version.published_at)}` : "None published"],
        ["Last time a call couldn't be served", !statusOk ? unknown : st.last_problem ? `${formatDateTime(st.last_problem.at)}: ${(st.last_problem.problems ?? []).map(humanize).join(", ") || "no reason given"}` : "Never"],
        [`Not ready in the last ${deliveries.lastDays} days`, counts ? String(counts.not_ready) : "Not known"],
      ]} />
      {last && <div className="tw:mt-4">{last.is_current ? <StatusBadge tone="success">Calls get the current settings</StatusBadge> : <StatusBadge tone="warning">The next call gets newer settings</StatusBadge>}</div>}
    </Section>
  );
}
