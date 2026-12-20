// Messaging, in the UI Kit (owner, 20 Dec 2026: the approved mock-up). Five tabs: Overview, Delivery (texts and
// emails in one list), Templates, Emails to businesses and Consent. The senders moved to the Providers page (Telnyx,
// the phone carrier, and Resend, the email service), where an owner changes them with a reason. Data comes from the
// zella_admin_* functions (sql/zella_admin_ops.sql); a customer's number and email address come masked from the database
// (D-292, sql/zella_admin_email_mask.sql). Nothing on this page sends a message: Send again puts the original reminder or
// follow up back in the queue, and the sender checks consent, opt outs and quiet hours again before anything goes out.
// Old addresses: /messaging/sms and /messaging/email open Delivery with that filter, /messaging/compliance opens
// Consent, /messaging/providers opens the Providers page.
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { navigate } from "../router";
import { Icon } from "@/Icon";
import { useOptions, useToast } from "./adminOps";
import { routeFor, tabPath, TABS } from "./messaging/messagingKit.js";
import { OverviewTab } from "./messaging/OverviewTab.jsx";
import { DeliveryTab } from "./messaging/DeliveryTab.jsx";
import { TemplatesTab } from "./messaging/TemplatesTab.jsx";
import { BusinessEmailsTab, ConsentTab } from "./messaging/OtherTabs.jsx";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

export default function MessagingPage({ me, sub, onOpenBusiness }) {
  const route = routeFor(sub);
  const [channel, setChannel] = useState(route.channel ?? "all");
  const [failedOnly, setFailedOnly] = useState(false);
  const [tick, setTick] = useState(0);
  const [toast, say] = useToast();
  const options = useOptions();
  // an old address goes to its new place once (Texts and Emails keep their filter)
  useEffect(() => { if (route.redirect) navigate(route.redirect); }, [route.redirect]);
  const tab = route.tab;
  const go = (k) => { setFailedOnly(false); navigate(tabPath(k)); };
  const openFailed = (ch) => { setChannel(ch); setFailedOnly(true); navigate(tabPath("delivery")); };
  return (
    <section className="zv tw:flex tw:flex-col tw:gap-4">
      <header className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:min-w-0">
          <h1 className="tw:m-0 tw:text-[length:var(--zella-text-page)] tw:font-bold tw:leading-tight">Messaging</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">The texts and emails Zella Voice sends for every business: what was sent, what failed, the templates and consent.</p>
        </div>
        <Button variant="outline" className={TAP} onClick={() => { options.reload(); setTick((t) => t + 1); }}><Icon name="refresh" size="sm" /> Refresh</Button>
      </header>
      <nav aria-label="Messaging sections" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, label]) => (
          <button key={k} type="button" aria-current={tab === k ? "page" : undefined} onClick={() => go(k)}
            className={`tw:inline-flex ${TAP} tw:items-center tw:whitespace-nowrap tw:border-0 tw:border-b-2 tw:border-solid tw:bg-transparent tw:px-3 tw:text-sm ${tab === k ? "tw:border-[var(--zella-coral)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {label}
          </button>
        ))}
      </nav>
      {tab === "overview" && <OverviewTab key={`o-${tick}`} onFailed={openFailed} onTab={go} />}
      {tab === "delivery" && <DeliveryTab key={`d-${tick}-${channel}-${failedOnly}`} channel={channel} onChannel={(c) => { setFailedOnly(false); setChannel(c); }}
        failedOnly={failedOnly} me={me} options={options.data} say={say} onOpenBusiness={onOpenBusiness} />}
      {tab === "templates" && <TemplatesTab key={`t-${tick}`} options={options.data} say={say} />}
      {tab === "business-emails" && <BusinessEmailsTab key={`b-${tick}`} onOpenBusiness={onOpenBusiness} />}
      {tab === "consent" && <ConsentTab key={`c-${tick}`} options={options} />}
      {toast}
    </section>
  );
}
