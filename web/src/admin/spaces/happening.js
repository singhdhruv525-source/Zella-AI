// Words for Happening now's events (zella_admin_happening_now codes, sql/zella_admin_industry_reads.sql). Admin actions
// use the shared audit words (catalog.json). An unknown code still reads as words. Pure: web/tests/spacesParts.test.mjs.
import { actionLabel } from "../../copy/auditActions.js";

const WORDS = {
  "business.created": (n) => (n ? `${n} was added` : "A business was added"),
  "business.went_live": (n) => (n ? `${n} went live` : "A business went live"),
  "business.suspended": (n) => (n ? `${n} was suspended` : "A business was suspended"),
  "business.reactivated": (n) => (n ? `${n} was reactivated` : "A business was reactivated"),
  "document.uploaded": (n) => (n ? `${n} uploaded a verification document` : "A verification document was uploaded"),
  "call.answered": (n) => (n ? `A call to ${n} was answered` : "A call was answered"),
};

export function happeningWords(event) {
  const name = event?.business_name || null;
  if (event?.code === "admin.action") {
    const label = actionLabel(event.action);
    return name ? `${label}: ${name}` : label;
  }
  const words = WORDS[event?.code];
  return words ? words(name) : "Something changed";
}
