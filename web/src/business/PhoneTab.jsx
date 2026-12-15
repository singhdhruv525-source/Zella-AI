// One business's page, Phone and integrations tab. Moved from BusinessDetails.jsx unchanged (BIZ-30); the page shell passes
// what it worked out from business_detail.
import { Pill } from "../OwnerOverview";
import { formatDateTime } from "../ownerFormat";
import { humanize } from "../copy/labels";
import { NumbersCard } from "./OverviewCards";
import { Card, Check, Facts, Empty, label } from "./shared";
import TextingProfileCard from "./TextingProfileCard";
import NumberOrderPanel from "../wizard/NumberOrderPanel";

const SOURCE_WORDS = { website: "Website form", meta: "Facebook and Instagram", google: "Google" };

// The one definition of connected, answering and live (sql/zella_connection_state.sql, docs/PRODUCT.md §9.1), the same
// the Overview, AI receptionists and Integrations pages read: business_detail's `connections`.
export function ConnectionsCard({ connections }) {
  if (!connections || !connections.available || !connections.state) {
    return <Card title="Connections"><Empty>Connection checks aren't switched on yet. Ask the Zella Voice team.</Empty></Card>;
  }
  const c = connections.state;
  const sources = (c.lead_sources ?? []).map((k) => SOURCE_WORDS[k] ?? humanize(k));
  return (
    <Card title="Connections" description={c.live ? "Live: the AI receptionist answers this business's calls." : "Not live yet. Each line says what is missing."}>
      <ul className="op-checks">
        <Check ok={c.business_state === "active"} title="Business switched on" detail={c.business_state === "active" ? "Active" : `${humanize(c.business_state ?? "unknown")}: live needs setup finished and the business switched on`} />
        <Check ok={c.phone} title="Phone number" detail={c.phone ? `${c.phone_numbers} active` : "No active number"} />
        <Check ok={c.vapi_linked} title="Voice connection" detail={c.vapi_linked ? "A number is linked to the AI receptionist" : "No number is linked to the AI receptionist yet"} />
        <Check ok={c.receptionist === "active"} title="AI receptionist" detail={c.receptionist === "none" ? "Not set up" : humanize(c.receptionist)} />
        <Check ok={c.answering} later title="Answering calls" detail={c.last_served_at ? `Last call answered ${formatDateTime(c.last_served_at)}` : "No call answered yet"} />
        <Check ok={c.calendar} later title="Calendar" detail={c.calendar ? "Connected" : "Not connected"} />
        <Check ok={c.leads} later title="Lead sources" detail={sources.length ? sources.join(", ") : "None connected"} />
        <Check ok={c.problems === 0} title="Connections needing attention" detail={c.problems ? `${c.problems} to fix (disconnected or in error)` : "None"} />
      </ul>
      <p className="op-muted op-gap-top">Email isn't tracked: there is no mailbox connection to check.</p>
    </Card>
  );
}

export default function PhoneTab({ data, b, setupData, phone, esc, can, businessId, edit = () => null }) {
  return (
    <div className="op-stack">
      <Card title="Setup choices" description="What the business asked for during setup." action={edit("integrations")}>
        {setupData.integrations ? (
          <Facts items={[
            ["Phone setup", label(phone?.mode)],
            ...(phone?.mode !== "new_number"
              ? [["Forward from", phone?.forward_from || phone?.existing_number], ["Forward when", label(phone?.forward_when)]]
              : []),
            ["Preferred area code", phone?.area_code],
            ["Call transfer number", setupData.integrations.transfer_number],
            ["Calendar", label(setupData.integrations.calendar)],
            ["Email", label(setupData.integrations.email)],
            ["Lead sources", Object.entries(setupData.integrations.lead_sources || {})
              .filter(([, on]) => on).map(([k]) => ({ meta: "Meta", website: "Website", google: "Google" })[k]).join(", ")],
          ]} />
        ) : <Empty>Phone and integrations step not completed yet.</Empty>}
      </Card>

      {/* the business's own Zella Voice number: picked, approved by a second owner, bought and assigned (owner, 14 Dec 2026).
          Always shown: without the tab's numbers the panel reads them itself, and says when that read failed, with Try
          again; it offers a number only once they are known (CodeAnt on #832) */}
      <Card title="Zella Voice number" description="Asked for here; a second Zella Voice owner approves every purchase.">
        <NumberOrderPanel businessId={businessId} areaCode={phone?.area_code ?? ""}
          numbers={data.numbers?.available && Array.isArray(data.numbers.rows) ? data.numbers.rows : undefined}
          forwarding={phone?.mode === "call_forwarding" || phone?.mode === "existing_number"} />
      </Card>
      {/* the fallback number is the Phone numbers card's last row; without the card (an older server) it stays a line */}
      <NumbersCard numbers={data.numbers} canAssign={can?.("telephony.manage")} businessId={businessId} fallback={esc ? esc.fallback_number ?? "" : undefined} />
      {esc && !data.numbers && <p className="op-muted">Fallback number, where calls go when the AI receptionist can't take them: {esc.fallback_number || "not set"}.</p>}
      <ConnectionsCard connections={data.connections} />
      <TextingProfileCard businessId={businessId} business={b} manage={can?.("telephony.manage")} />
      {data.integrations.length > 0 && (
        <Card title="Other provider records" description="Store and other provider connections recorded for this business. Numbers, calendars and lead sources are checked above.">
        <div className="owner-table-wrap" tabIndex={0}>
          <table className="owner-table">
            <thead><tr><th>Provider</th><th>Type</th><th>Status</th><th>Account</th><th>Last sync</th><th>Error</th></tr></thead>
            <tbody>
              {data.integrations.map((i) => (
                <tr key={i.id}>
                  <td className="op-cap">{i.provider}</td>
                  <td>{humanize(i.integration_type)}</td>
                  <td><Pill tone={i.status === "active" ? "success" : i.status === "error" ? "danger" : "neutral"}>{i.status}</Pill></td>
                  <td>{i.account_email || <span className="op-muted">Not shown</span>}</td>
                  <td>{formatDateTime(i.last_synced_at)}</td>
                  <td className="op-muted">{i.error_message ? "The connection reported a problem. The business can reconnect it in Settings, Integrations." : "No problems"}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        </Card>
      )}
    </div>
  );
}
