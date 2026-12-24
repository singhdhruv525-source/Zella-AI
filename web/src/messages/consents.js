import { supabase } from "../supabase";

// Whether the customer may be called, texted and emailed, as the database says it (sql/zella_contact_choices.sql): { call, sms, email }, each "opted_in",
// "opted_out" or null. A failed read, or nobody found, throws: a caller never takes it for "no opt out".
export async function loadConsents(businessId, person) {
  if (!person) return null;
  const { data, error } = await supabase.rpc("zella_contact_choices", { p_business_id: businessId, p_customer_ids: [person.id], p_numbers: [] });
  if (error) throw error;
  if (!data?.people?.[person.id]) throw new Error("Their contact preferences weren't found.");
  return data.people[person.id];
}
