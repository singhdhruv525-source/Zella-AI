// The invitation email (staff-invite function). resend: Send again (D-199): its checks, limits and re-dating run on the server right before the email
import { supabase } from "../supabase";
export async function sendInvitationEmail(invitationId, resend = false) {
  const { data, error } = await supabase.functions.invoke("staff-invite", { body: resend ? { invitationId, resend: true } : { invitationId } });
  if (error) {
    let message = "The invitation email could not be sent. Try again.";
    try { message = (await error.context?.json())?.error ?? message; } catch { /* keep the general message */ }
    throw new Error(message);
  }
  return data ?? {};
}
