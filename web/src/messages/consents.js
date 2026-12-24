import { supabase } from "../supabase";
import { readConsents } from "./messageModel";

// The customer's newest service consent for calls, texts and emails: { call, sms, email }, each "opted_in", "opted_out" or missing.
export const loadConsents = (businessId, person) => readConsents(supabase, businessId, person);
