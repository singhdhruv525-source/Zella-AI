// Development only: the REAL one business page (BusinessDetails.jsx) at /dev/mockups/bizb-<tab>, for screenshots of
// the built page with fake server answers (the screenshot script routes the edge function and the database reads).
// Never shipped (MockupsPage is a /dev/ page). bizb-people-readonly: an admin who can only look.
import { useState } from "react";
import BusinessDetails from "../BusinessDetails";

const FULL = ["businesses.view", "businesses.manage", "businesses.lifecycle", "billing.view", "billing.manage", "audit.view", "support.manage", "integrations.manage", "telephony.manage"];
const LOOK = ["businesses.view"];

export function builtBusinessPage(tab, readOnly = false) {
  return function BuiltBusiness() {
    const [t, setT] = useState(tab);
    const perms = readOnly ? LOOK : FULL;
    return <BusinessDetails businessId="0c000000-0000-0000-0000-0000000000b1" can={(p) => perms.includes(p)} tab={t} onTab={setT} onBack={() => {}} onOpenSetup={() => {}} />;
  };
}
