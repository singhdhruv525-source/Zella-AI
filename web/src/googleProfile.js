// Google reviews on the Reviews page (owner decisions D-87 and D-90; the google-profile edge function and
// sql/zella_google_profile_sign_in.sql): what the page says, worked out from the database's answer
// (zella_google_profile_status) and google-profile's answers. Pure, so it is tested without a browser
// (googleProfile.test.mjs). Every word here is read by people: no dashes or hyphens (BRD-2). The server decides; a
// button this hides is also refused there (UX-3).

const OWNER_ONLY = "Only the business owner can connect Google, because replies are posted on Google in the business's name. Ask the owner to connect it.";
const OWNER_CHANGES = "Only the business owner can change or disconnect Google, because replies are posted on Google in the business's name.";
const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;

// The card at the top of the page: a badge, its tone, one sentence, and the one action this person may take
// ("connect", "choose", "manage" or none, with why not).
export function googleCard(s, role) {
  const st = s?.status ?? "not_connected";
  const link = s?.link ?? null;
  const verified = link?.verification === "google_sign_in";
  const waiting = Number(s?.waiting) || 0;
  const mayAct = role === "owner" && s?.can_connect === true;
  const why = mayAct ? null : role === "owner"
    ? "Google can't be connected right now. Sign in again with your two step code, and check the business isn't paused."
    : OWNER_ONLY;
  const act = (a) => (mayAct ? a : null);
  const out = (badge, tone, text, action) => ({ badge, tone, action: act(action), why, text });

  if (st === "connected" && verified) {
    const when = s.live ? "Reviews are read every 6 hours." : "Reviews come in once the Zella Voice team switches Google reviews on.";
    // the owner sees Disconnect (or nothing to explain); anyone else is told who can change it
    return { ...out("Connected", "success", `Linked to ${link.title ?? "your Google profile"}, signed in as ${s.google_email ?? "your Google account"}. ${when}`, "manage"),
      why: role === "owner" ? null : OWNER_CHANGES };
  }
  const wait = waiting ? ` ${plural(waiting, "approved reply is", "approved replies are")} waiting` : "";
  if (st === "connected") {
    return out("Choose your profile", "warning", `Signed in as ${s.google_email ?? "your Google account"}. Choose which Google profile belongs to this business.${wait ? `${wait} to post.` : ""}`, "choose");
  }
  if (st === "needs_reconnect") {
    return out("Reconnect needed", "danger",
      `Google stopped accepting the sign in, so reviews aren't read and replies aren't posted. Connect Google again.${wait ? `${wait} to post.` : ""}`, "connect");
  }
  if (st === "disconnected") {
    return out("Disconnected", "", `Google is disconnected.${wait ? `${wait}: ${waiting === 1 ? "it posts" : "they post"} if you connect the same profile within 7 days.` : ""}`, "connect");
  }
  if (link && !verified) {
    return out("Not verified", "warning", "Your Google profile was added by typing its numbers, so it isn't confirmed. Connect Google to keep receiving reviews.", "connect");
  }
  return out("Not connected", "", "Connect Google to bring your Google reviews in and post the replies you approve.", "connect");
}

// The profiles Google listed for the owner's own sign in (zella_google_profile_candidates)
const NOT_LINKABLE = {
  not_verified: "Google hasn't verified this profile yet. Verify it in Google first.",
  google_role: "You need to be an owner or manager of this profile in Google.",
};
export function candidateRows(list) {
  return (Array.isArray(list) ? list : [])
    .filter((c) => c && typeof c.id === "string" && typeof c.title === "string")
    .map((c) => ({ id: c.id, title: c.title, address: c.address_line ?? "", canLink: c.can_link === true,
      why: c.can_link === true ? null : NOT_LINKABLE[c.reason] ?? "This profile can't be linked." }));
}

export function linkWords(r) {
  const n = Number(r?.not_posted) || 0;
  return `Linked to ${r?.location_title ?? "your Google profile"}.${n ? ` ${plural(n, "approved reply was", "approved replies were")} for your other profile, so ${n === 1 ? "it wasn't" : "they weren't"} posted.` : ""}`;
}

export function disconnectWords(revoked) {
  return revoked === false
    ? "Disconnected here. Google didn't confirm it removed access, so remove Zella Voice in your Google account settings too."
    : "Google disconnected.";
}

// google-profile's short error names, in words: what happened, whether anything was saved, what to do (UX-10)
const REASONS = {
  not_allowed: "Only the business owner can connect Google. Nothing was changed.",
  two_step_required: "Sign in again with your two step code, then try once more. Nothing was changed.",
  business_not_active: "This business is paused or closed, so Google can't be connected. Nothing was changed.",
  link_expired: "Google wasn't connected: the sign in took too long or was already used. Start again.",
  not_your_sign_in: "Google wasn't connected: someone else started this sign in. Start it again from this page.",
  scope_missing: "Google wasn't connected: access to your Business Profile wasn't allowed. Start again and allow it when Google asks.",
  no_refresh_token: "Google wasn't connected: Google didn't give lasting access. Start again and allow access when asked.",
  no_google_account: "Google wasn't connected: Google didn't say which account it is. Start again.",
  access_denied: "Google wasn't connected: access wasn't allowed on Google's page.",
  invalid_grant: "Google wasn't connected: Google's sign in had expired. Start again.",
  google_list_unavailable: "You're signed in, but Google didn't send your profiles. Connect Google again to see them.",
  choice_expired: "That list is out of date. Nothing was linked. Connect Google again to see your profiles.",
  profile_not_verified: "Google hasn't verified that profile. Nothing was linked. Verify it in Google, then connect again.",
  google_role_not_allowed: "You need to be an owner or manager of that profile in Google. Nothing was linked.",
  linked_elsewhere: "Another business on Zella Voice already linked this Google profile. Nothing was changed. Contact Zella Voice support if it's yours.",
  provider_not_configured: "Google sign in isn't set up yet. Nothing was changed. Contact Zella Voice support.",
  provider_unavailable: "Google didn't answer. Nothing was changed. Try again in a minute.",
  rate_limited: "Too many attempts. Wait a minute and try again.",
  sign_in_required: "Your sign in has ended. Sign in again and try once more.",
  not_configured: "Google reviews aren't available yet. Contact Zella Voice support.",
};
export function googleReason(code) { return REASONS[code] ?? "Something went wrong. Nothing was changed. Try again."; }

// google-profile's finish answer, on the page of the business that is open: the list only for the business that
// started the sign in (the answer names it), otherwise a notice and nothing shown
export function finishResult(r, businessId) {
  if (!r?.ok) return { banner: { tone: "error", text: googleReason(r?.error) } };
  if (r.business_id !== businessId) {
    return { banner: { tone: "warning", text: "That Google sign in was for another business on your account. Open that business to choose its profile. Nothing was linked here." } };
  }
  return { choices: r.candidates ?? [] };
}

// back from Google's page with ?google=cancelled|error&reason=...
export function googleReturn(search) {
  const q = new URLSearchParams(search ?? "");
  const outcome = q.get("google");
  if (outcome !== "cancelled" && outcome !== "error") return null;
  return { tone: outcome === "cancelled" ? "warning" : "error", text: googleReason(q.get("reason") ?? "") };
}

// the address without the return notice, once it has been read, so a reload doesn't show it again
export function withoutGoogleReturn(search) {
  const q = new URLSearchParams(search ?? "");
  q.delete("google");
  q.delete("reason");
  const rest = q.toString();
  return rest ? `?${rest}` : "";
}

// a reply's last try (D-90.3: the two "not posted" endings keep the approved words in history)
const NOT_POSTED = {
  other_profile: "Not posted: a different Google profile was connected",
  google_disconnected: "Not posted: Google was disconnected",
};
export function postNote(review) {
  const e = review?.post_error;
  if (!e) return null;
  return NOT_POSTED[e] ?? `Last try: ${e}`;
}
