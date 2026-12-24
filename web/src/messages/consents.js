import { supabase } from "../supabase";
import { consentRows, latestConsents } from "./messageModel";

// The customer's newest service consent for calls, texts and emails: { call, sms, email }, each "opted_in", "opted_out" or missing.
// A failed read throws: a caller never takes it for "no opt out".
export async function loadConsents(businessId, person) {
  if (!person) return null;
  const { data, error } = await supabase.from("contact_consents").select("channel, status, recorded_at, evidence").eq("business_id", businessId).eq("purpose", "transactional")
    .in("channel", ["call", "sms", "email"]).or(consentRows(person)).order("recorded_at", { ascending: false }).limit(200);
  if (error) throw error;
  return latestConsents(data);
}
