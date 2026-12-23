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
// source: the review link's own state from zella_reviews_list (it stops after 5 failed reads); listFailed: that list
// didn't load, so whether reviews are read is unknown (never claimed; CodeAnt on #271)
export function googleCard(s, role, source, { listFailed = false } = {}) {
  const st = s?.status ?? "not_connected";
  const link = s?.link ?? null;
  const verified = link?.verification === "google_sign_in";
  const waiting = Number(s?.waiting) || 0;
  const mayAct = role === "owner" && s?.can_connect === true;
  const why = mayAct ? null : role === "owner"
    ? "Google can't be connected right now. If it keeps happening, contact Zella Voice support."
    : OWNER_ONLY;
  const act = (a) => (mayAct ? a : null);
  const out = (badge, tone, text, action) => ({ badge, tone, action: act(action), why, text });

  if (st === "connected" && verified && source?.status === "error") {
    return { ...out("Stopped", "danger", `Linked to ${link.title ?? "your Google profile"}, but Google didn't answer 5 times in a row, so reviews aren't read and replies aren't posted. Disconnect, then connect Google again to start again.`, "manage"),
      why: role === "owner" ? null : OWNER_CHANGES };
  }
  if (st === "connected" && verified && listFailed) {
    return { ...out("Connected", "success", `Linked to ${link.title ?? "your Google profile"}, signed in as ${s.google_email ?? "your Google account"}. We couldn't check whether reviews are being read.`, "manage"),
      why: role === "owner" ? null : OWNER_CHANGES, retry: true };
  }
  if (st === "connected" && verified) {
    const when = s.live ? "Reviews are read every hour." : "Reviews come in once the Zella Voice team switches Google reviews on.";
    // the owner sees Disconnect (or nothing to explain); anyone else is told who can change it
    return { ...out("Connected", "success", `Linked to ${link.title ?? "your Google profile"}, signed in as ${s.google_email ?? "your Google account"}. ${when}`, "manage"),
      why: role === "owner" ? null : OWNER_CHANGES };
  }
  const wait = waiting ? ` ${plural(waiting, "approved reply is", "approved replies are")} waiting` : "";
  if (st === "connected") {
    return out("Choose your profile", "warning", `Signed in as ${s.google_email ?? "your Google account"}. Choose which Google profile belongs to this business.${wait ? `${wait} to post.` : ""}`, "choose");
  }
  if (st === "needs_reconnect") {
    return out("Needs reconnecting", "danger",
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
  // the business was paused or closed since the list was made (google-profile, CodeAnt nitpick on #268)
  business_not_active: "This business is paused or closed, so no profile can be linked now.",
};
export function candidateRows(list) {
  return (Array.isArray(list) ? list : [])
    .filter((c) => c && typeof c.id === "string" && typeof c.title === "string")
    .map((c) => ({ id: c.id, title: c.title, address: c.address_line ?? "", canLink: c.can_link === true,
      why: c.can_link === true ? null : NOT_LINKABLE[c.reason] ?? "This profile can't be linked.",
      // the database says the profile's address doesn't name the business's city: ask before linking, never block
      elsewhere: c.other_place === true && c.address_line && c.business_place ? {
        title: "Link a profile in another place?",
        text: `This profile's address is ${c.address_line}. This business is in ${c.business_place}. Replies post in this profile's name.`,
      } : null }));
}

// Google listed more than google-profile reads (complete: false in the finish answer): say only the first ones are
// here; unknown (the later "candidates" answer) or complete claims nothing (CodeAnt on #271)
export function listNote(rows, complete) {
  if (complete !== false) return null;
  const n = (Array.isArray(rows) ? rows : []).length;
  return `Only the first ${n === 1 ? "profile Google listed is" : `${n} profiles Google listed are`} shown. If this business's profile isn't one of them, contact Zella Voice support.`;
}

export function linkWords(r) {
  const n = Number(r?.not_posted) || 0;
  return `Linked to ${r?.location_title ?? "your Google profile"}.${n ? ` ${plural(n, "approved reply was", "approved replies were")} for your other profile, so ${n === 1 ? "it wasn't" : "they weren't"} posted.` : ""}`;
}

// revoked: true Google confirmed, false it didn't, null nothing was sent (already disconnected, CodeAnt on #271)
export function disconnectWords(revoked) {
  if (revoked === null) return "Google was already disconnected. If Zella Voice still shows in your Google account settings, remove it there.";
  return revoked === false
    ? "Disconnected here. Google didn't confirm it removed access, so remove Zella Voice in your Google account settings too."
    : "Disconnected from Google. Zella Voice no longer reads your reviews or posts replies.";
}

// the disconnect question: with Google reviews switched off, waiting replies also need them switched on (CodeAnt on #271)
export function disconnectQuestion(live) {
  return `Zella Voice stops reading your Google reviews and posting replies. Reviews already here stay. Approved replies wait 7 days and post ${live === true
    ? "if you connect this same profile again."
    : "only if you connect this same profile again and the Zella Voice team switches Google reviews on."}`;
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
  sign_in_required: "You've been signed out. Sign in again and try once more.",
  not_configured: "Google reviews aren't available yet. Contact Zella Voice support.",
  // the answer never arrived: the server may have saved it, so never "nothing was changed" (CodeAnt on #271)
  no_answer: "We didn't get an answer, so we can't tell if this went through. Check Google's status on this page before you try again.",
};
// google-profile's answer when none arrived, or it couldn't be read
export function lostAnswer() { return { ok: false, error: "no_answer" }; }
export function googleReason(code) { return REASONS[code] ?? "Google wasn't connected. Nothing was changed. Try again, or contact Zella Voice support if it keeps happening."; }

// google-profile's finish answer, on the page of the business that is open: the list only for the business that
// started the sign in (the answer names it), otherwise a notice and nothing shown
export function finishResult(r, businessId) {
  // the connection was saved and only the list failed: never "nothing was changed"
  if (!r?.ok && r?.saved === true && r?.error !== "google_list_unavailable") {
    return { banner: { tone: "warning", text: "You're signed in to Google, but your profiles didn't load. Use Choose your profile to see them." } };
  }
  if (!r?.ok && r?.error === "no_answer") return { banner: { tone: "warning", text: googleReason("no_answer") } };
  if (!r?.ok) return { banner: { tone: "error", text: googleReason(r?.error) } };
  if (r.business_id !== businessId) {
    return { banner: { tone: "warning", text: "That Google sign in was for another business on your account. Open that business to choose its profile. Nothing was linked here." } };
  }
  return r.complete === false ? { choices: r.candidates ?? [], complete: false } : { choices: r.candidates ?? [] };
}

// what a finish left behind for this business: "saved", "unknown" (no answer came), or null (nothing here)
export function afterFinish(r, businessId) {
  if (r?.ok) return r.business_id === businessId ? "saved" : null;
  if (r?.error === "no_answer") return "unknown";
  return r?.saved === true ? "saved" : null;
}

// Google's status couldn't be read: after an action it never says nothing changed (CodeAnt on #271)
export function statusFailed(after) {
  if (after === "saved") return "That was saved, but this page couldn't refresh Google's status.";
  if (after === "unknown") return "Google's status didn't load, so we can't tell if that went through.";
  return "Google's status didn't load. Nothing changed.";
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
// the database's own words for the other endings (sql/zella_google_profile_sign_in.sql, zella_review_post_result), by how
// they start. With no answer from Google the reply may be there, so it is never called not posted
const LAST_TRY = [
  [/^(No answer came back from Google|Google answered nothing)/, "No answer came back from Google, so the reply may be there. Check it on Google before you try again."],
  [/^Zella Voice couldn't use this business's Google sign.in/, "Not posted: Zella Voice couldn't use your Google sign in. Try posting it again. If it keeps happening, disconnect Google and connect it again."],
  [/^Zella Voice couldn't check the review/, "Not posted: we couldn't check the review on Google first. Try posting it again."],
  [/^Google didn't give Zella Voice access/, "Not posted: Google didn't give Zella Voice access. Try posting it again."],
];
// only on a reply that failed: a reopened one keeps its old post_error in the database
export function postNote(review) {
  const e = review?.post_error;
  if (!e || review?.status !== "failed") return null;
  return NOT_POSTED[e] ?? LAST_TRY.find(([start]) => start.test(e))?.[1] ?? "Not posted: Google didn't accept the reply. Try posting it again.";
}

// The approve button and its answer say what will really happen (owner review of #271, UX-2, NN-11). live: whether
// Google reviews are switched on (reviews_list.live); a Google review from before the sign in (origin_known false,
// D-90.3 option A) never posts, nor one from another profile than the one linked and connected now (origin_linked,
// from the server; CodeAnt on #271).
const linkedNow = (list) => list?.source?.verification === "google_sign_in" && list?.source?.status === "active";
export function approveLabel(review, list) {
  if (review?.provider === "manual") return "Approve and copy";
  return list?.live === true && linkedNow(list) && review?.origin_linked === true ? "Approve and post" : "Approve";
}
export function approvedWords(answer, list, review) {
  if (answer === "will_post") return "Approved. It will be posted on Google in the next few minutes.";
  if (review?.origin_known === false) {
    return "Approved, but it won't be posted. This review came in before Google was connected, so post this reply on Google yourself.";
  }
  // the screen team's words (owner-reviewer and UX writer, D-90.3): another profile linked and connected now never gets
  // it; Google off for this profile waits for the switch; otherwise Google isn't connected and the 7 days run from the
  // disconnect (review_sources.waiting_since), not from the approval
  if (review?.origin_other_profile === true) {
    return "Approved, but it won't be posted. This review came from a different Google profile than the one connected now. The reply is kept in its history.";
  }
  if (linkedNow(list) && review?.origin_linked === true && list?.live !== true) return "Approved. It will post once the Zella Voice team switches Google reviews on.";
  return list?.live === true
    ? "Approved. Google isn't connected right now, so it can't post yet. It will post if the Google profile it came from is connected within 7 days of the disconnect. If not, it won't be posted, and the reply is kept."
    : "Approved. Google isn't connected right now, so it can't post yet. It will post only if the Google profile it came from is connected within 7 days of the disconnect and the Zella Voice team switches Google reviews on. If not, it won't be posted, and the reply is kept.";
}

// the approval's words from a fresh read of the list (another tab or person may have changed Google since this page
// loaded, CodeAnt on #271): this review's fresh row only, never its pre-approval copy; without one, no reason is
// claimed. A post is promised only when the fresh read still says it will post: live, linked and connected, and this
// review from that profile; a disconnect or a profile change meanwhile reads as waiting (CodeAnt nitpick on #271)
export function approvedAfter(answer, fresh, review) {
  const row = fresh && Array.isArray(fresh.reviews) ? fresh.reviews.find((x) => x?.id === review?.id) : null;
  if (answer === "will_post") {
    if (!row) return "Approved. Google's status is at the top of this page.";
    return fresh.live === true && linkedNow(fresh) && row.origin_linked === true
      ? approvedWords("will_post", fresh, row) : approvedWords("waiting_for_google", fresh, row);
  }
  if (!row) return "Approved. It can't post yet. Google's status is at the top of this page.";
  return approvedWords(answer, fresh, row);
}
