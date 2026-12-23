import { useEffect, useRef, useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill } from "./BusinessUI";
import { Empty, PageHead, Segment, friendly, useLoad } from "./BusinessShared";
import { formatDay, timeAgo } from "./businessTime";
import { afterFinish, approveLabel, approvedAfter, candidateRows, disconnectQuestion, disconnectWords, finishResult, googleCard, googleReason, googleReturn, linkWords, listNote, lostAnswer, postNote, statusFailed, withoutGoogleReturn } from "./googleProfile";

// Reviews: every review gets a reply draft at once (a short standard reply, or an AI rewrite when switched on).
// Nothing is posted until an owner, admin or manager approves the exact words. Google reviews come in and approved
// replies go out through the Review Replies workflow; reviews from other sites are pasted in and the approved reply
// copied back by hand. Database: sql/zella_reviews.sql (zella_reviews_list, zella_review_decide, zella_review_add).
// Google (owner decisions D-87 and D-90): only the business owner connects, by signing in on Google's own page and
// picking the profile from the list Google returns (the google-profile edge function and
// sql/zella_google_profile_sign_in.sql decide everything; nothing is typed). Other roles see why they can't.
// Phone layout patterns from UXKIN (D-82): Verse "Connecting streaming service" (connect prompt, then a plain list of
// the account's items to pick) and Gowalla "Delete an account" (a confirmation that states the consequence).

const TABS = [["drafted", "To reply"], ["approved", "Approved"], ["posted", "Posted"], ["skipped", "Skipped"], ["all", "All"]];
const STATUS = {
  drafted: ["warning", "New"], approved: ["info", "Approved"], posting: ["info", "Posting"], posted: ["success", "Posted"],
  skipped: ["", "Skipped"], failed: ["danger", "Failed"], replied_elsewhere: ["success", "Answered"],
};
const CODES = {
  ALREADY_DECIDED: "Someone already decided this one. The list has been refreshed.",
  REPLY_LENGTH: "The reply needs 2 to 4,000 characters.",
  REPLY_TEXT: "Replies are plain text. Remove the code or tags.",
  INVALID_RATING: "Pick 1 to 5 stars.",
  REVIEW_TOO_LONG: "That review is longer than 5,000 characters.",
  TOO_MANY_REVIEWS: "That's 50 reviews added today. Try again tomorrow.",
};
const say = (error) => CODES[error?.message?.trim()] ?? friendly(error);
const missing = (e) => e && (e.code === "PGRST202" || /could not find|does not exist/i.test(e.message ?? ""));

function Stars({ value }) {
  return (
    <span className="rv-stars" role="img" aria-label={`${value} out of 5 stars`}>
      {[1, 2, 3, 4, 5].map((n) => <span key={n} className={n <= value ? "on" : ""}>★</span>)}
    </span>
  );
}

function AddReview({ workspace, onClose, onSaved }) {
  const [form, setForm] = useState({ site: "", author: "", rating: 5, body: "" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (key) => (e) => setForm({ ...form, [key]: e.target.value });
  async function save(event) {
    event.preventDefault();
    setBusy(true);
    setError("");
    const { error: addError } = await supabase.rpc("zella_review_add", {
      p_business_id: workspace.id, p_site: form.site, p_author: form.author, p_rating: Number(form.rating), p_body: form.body,
    });
    setBusy(false);
    if (addError) return setError(say(addError));
    onSaved("Review added with a reply draft.");
  }
  return (
    <Modal icon="rate_review" title="Add a review" busy={busy} onClose={onClose}
      description="For reviews on Facebook, Yelp or anywhere else. You'll get a reply draft to check, then copy it back to the site.">
      <form className="ba-form-grid ba-modal-body" onSubmit={save}>
        {error && <div className="ba-banner error full">{error}</div>}
        <Field label="Site"><input value={form.site} maxLength={40} onChange={set("site")} placeholder="For example: Yelp" /></Field>
        <Field label="Reviewer's name"><input value={form.author} maxLength={120} onChange={set("author")} placeholder="As shown on the review" /></Field>
        <Field label="Stars">
          <select value={form.rating} onChange={set("rating")}>{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n} star{n > 1 ? "s" : ""}</option>)}</select>
        </Field>
        <Field label="What they wrote" full><textarea rows={4} maxLength={5000} value={form.body} onChange={set("body")} /></Field>
        <div className="full ba-form-actions">
          <button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="submit" className="ba-btn primary" disabled={busy}>{busy ? "Adding…" : "Add review"}</button>
        </div>
      </form>
    </Modal>
  );
}

async function callGoogle(body) {
  const { data, error } = await supabase.functions.invoke("google-profile", { body });
  if (!error) return data ?? lostAnswer();
  // no answer, or one that can't be read: the server may have done it, so never "nothing was changed" (CodeAnt on #271)
  try { return (await error.context?.json?.()) ?? lostAnswer(); } catch { return lostAnswer(); }
}

// Back from Google: the code and state arrive in the address fragment. The sign in is finished here, once, with this
// person's own sign in; google-profile checks they started it.
let finishing;
function startGoogleFinish() {
  const frag = new URLSearchParams(typeof window === "undefined" ? "" : window.location.hash.slice(1));
  const code = frag.get("google_code"), state = frag.get("google_state");
  if (!code || !state) return null;
  window.history.replaceState(null, "", window.location.pathname);   // used once; kept out of history
  return callGoogle({ action: "finish", code, state });
}

// The profiles Google listed for the owner's own sign in: tap one to link it (only linkable ones are buttons).
function ChooseProfile({ list, complete, onClose, onLinked, onRefresh }) {
  const rows = candidateRows(list);
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  // a profile somewhere else than the business: shown first, in this same pop-up; never blocked (owner review of #271)
  const [ask, setAsk] = useState(null);
  // the button pressed goes away with the view it is in, or is off while it links: focus moves to the question, back to
  // the profile that opened it, and back to the button of a link that failed (CodeAnt on #271)
  const places = useRef({});   // the question ("ask"), its Link it anyway ("link"), and each profile's button by id
  const goTo = useRef("");
  useEffect(() => {
    if (busy || !goTo.current) return;
    places.current[goTo.current]?.focus();
    goTo.current = "";
  }, [ask, busy]);
  const place = (key) => (el) => { places.current[key] = el; };
  async function pick(r) {
    if (r.elsewhere && ask?.id !== r.id) { goTo.current = "ask"; return setAsk(r); }
    goTo.current = ask ? "link" : r.id;
    setBusy(r.id);
    setError("");
    const res = await callGoogle({ action: "link", candidate_id: r.id });
    setBusy("");
    if (!res?.ok) { if (res?.error === "no_answer") onRefresh(); return setError(googleReason(res?.error)); }
    onLinked(linkWords(res));
  }
  return (
    <Modal icon="storefront" title={ask ? ask.elsewhere.title : "Choose your Google profile"} busy={!!busy} onClose={onClose}
      description={ask ? null : "These are the Business Profiles your Google account manages. Pick the one for this business."}>
      <div className="ba-modal-body">
        {error && <div className="ba-banner error" role="alert">{error}</div>}
        {!ask && listNote(rows, complete) && <div className="ba-banner warning" role="status">{listNote(rows, complete)}</div>}
        {ask ? (
          <>
            <div ref={place("ask")} tabIndex={-1} role="group" aria-label={ask.elsewhere.title} aria-describedby="rv-ask" className="rv-ask">
              <div id="rv-ask"><p><strong>{ask.title}</strong></p><p>{ask.elsewhere.text}</p></div>
            </div>
            <div className="ba-form-actions rv-confirm">
              <button type="button" className="ba-btn" disabled={!!busy} onClick={() => { goTo.current = ask.id; setAsk(null); setError(""); }}>Choose another profile</button>
              <button ref={place("link")} type="button" className="ba-btn primary" disabled={!!busy} onClick={() => pick(ask)}>{busy === ask.id ? "Linking…" : "Link it anyway"}</button>
            </div>
          </>
        ) : !rows.length ? (
          <Empty icon="storefront" title="No Business Profiles on this Google account">
            Connect Google again with the account that owns your Business Profile.
          </Empty>
        ) : (
          <ul className="rv-choices">
            {rows.map((r) => (
              <li key={r.id}>
                {r.canLink ? (
                  <button ref={place(r.id)} type="button" className="rv-choice" disabled={!!busy} onClick={() => pick(r)}>
                    <span><strong>{r.title}</strong>{r.address && <small>{r.address}</small>}</span>
                    <span className="rv-choice-go">{busy === r.id ? "Linking…" : <Icon name="chevron_right" size="sm" />}</span>
                  </button>
                ) : (
                  <div className="rv-choice is-off">
                    <span><strong>{r.title}</strong>{r.address && <small>{r.address}</small>}<small className="rv-choice-why">{r.why}</small></span>
                  </div>
                )}
              </li>
            ))}
          </ul>
        )}
      </div>
    </Modal>
  );
}

function ConfirmDisconnect({ live, onClose, onDone }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function go() {
    setBusy(true);
    setError("");
    const r = await callGoogle({ action: "disconnect", business_id: onDone.businessId });
    setBusy(false);
    if (!r?.ok) { if (r?.error === "no_answer") onDone.refresh(); return setError(googleReason(r?.error)); }
    onDone.done(disconnectWords(r.revoked));
  }
  return (
    <Modal icon="link_off" title="Disconnect Google?" busy={busy} onClose={onClose}
      description={disconnectQuestion(live)}>
      <div className="ba-modal-body">
        {error && <div className="ba-banner error" role="alert">{error}</div>}
        <div className="ba-form-actions rv-confirm">
          <button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="button" className="ba-btn danger" onClick={go} disabled={busy}>{busy ? "Disconnecting…" : "Disconnect"}</button>
        </div>
      </div>
    </Modal>
  );
}

// Google on the Reviews page: the state in words, the one action this person may take, or why they can't.
function GoogleCard({ workspace, source, listFailed, onNotice, onLinked }) {
  const status = useLoad(async () => {
    const { data, error } = await supabase.rpc("zella_google_profile_status", { p_business_id: workspace.id });
    if (error) { if (missing(error)) return { missing: true }; throw new Error("Google's status didn't load."); }
    return data;
  }, [workspace.id]);
  // what the last read of the status follows: "saved", "unknown" or nothing, for the words when that read fails
  const [after, setAfter] = useState(null);
  const again = (what) => { setAfter(what); status.reload(); };
  const [busy, setBusy] = useState("");
  const [banner, setBanner] = useState(() => googleReturn(typeof window === "undefined" ? "" : window.location.search));
  const [choices, setChoices] = useState(null);
  const [complete, setComplete] = useState(undefined);   // the finish answer's complete flag (false: Google's list was cut)
  const [confirm, setConfirm] = useState(false);
  // Choose your profile is off while its list loads, so the chooser can't remember it: closing goes back to it from here
  const chooseButton = useRef(null);
  const chose = useRef(false);
  useEffect(() => {
    if (!choices && chose.current && document.activeElement === document.body) chooseButton.current?.focus();
    chose.current = Boolean(choices);
  }, [choices]);

  useEffect(() => {
    // the return notice is now in the page: take it out of the address, so a reload doesn't show it again
    if (googleReturn(window.location.search)) {
      window.history.replaceState(null, "", window.location.pathname + withoutGoogleReturn(window.location.search) + window.location.hash);
    }
  }, []);

  useEffect(() => {
    // started once per page load; every run of this effect waits for the same answer
    finishing ??= startGoogleFinish();
    if (!finishing) return;
    let live = true;
    setBusy("finish");
    finishing.then((r) => {
      if (!live) return;
      setBusy("");
      finishing = null;
      const f = finishResult(r, workspace.id);   // only the business that started the sign in shows its profiles
      if (f.choices) { setChoices(f.choices); setComplete(f.complete); }
      else setBanner(f.banner);
      again(afterFinish(r, workspace.id));
    });
    return () => { live = false; };
  }, []);   // eslint-disable-line react-hooks/exhaustive-deps

  async function connect() {
    setBusy("start");
    setBanner(null);
    const r = await callGoogle({ action: "start", business_id: workspace.id });
    if (r?.ok && typeof r.url === "string" && r.url.startsWith("https://accounts.google.com/")) { window.location.assign(r.url); return; }
    setBusy("");
    setBanner({ tone: "error", text: googleReason(r?.error) });
  }
  async function choose() {
    setBusy("choose");
    setBanner(null);
    const r = await callGoogle({ action: "candidates", business_id: workspace.id });
    setBusy("");
    if (!r?.ok) return setBanner({ tone: "error", text: googleReason(r?.error) });
    if (!(r.candidates ?? []).length) return setBanner({ tone: "warning", text: googleReason("choice_expired") });
    setComplete(undefined);   // this answer doesn't say whether Google's list was cut: nothing claimed
    setChoices(r.candidates);
  }

  const s = status.data;
  let body;
  if (busy === "finish") body = <p className="rv-google-text" role="status">Finishing the Google sign in…</p>;
  else if (status.loading && !s) body = <p className="rv-google-text" role="status">Loading Google's status…</p>;
  else if (status.error) {
    body = <p className="rv-google-text" role="alert">{statusFailed(after)} <button type="button" className="ba-link" onClick={status.reload}>Try again</button></p>;
  } else if (s?.missing) {
    body = <p className="rv-google-text">Connecting Google needs the latest Zella Voice update. Until then, add reviews by hand.</p>;
  } else {
    const c = googleCard(s, workspace.role, source, { listFailed });
    body = (
      <>
        <div className="rv-google-head"><Icon name="storefront" size="sm" /><strong>Google reviews</strong><Pill tone={c.tone}>{c.badge}</Pill></div>
        <p className="rv-google-text">{c.text}{c.retry && <> <button type="button" className="ba-link" onClick={onLinked}>Try again</button></>}</p>
        {c.why && <p className="rv-google-why">{c.why}</p>}
        {c.action && (
          <div className="rv-google-actions">
            {c.action === "connect" && <button type="button" className="ba-btn primary" disabled={!!busy} onClick={connect}>{busy === "start" ? "Opening Google…" : "Connect Google"}</button>}
            {c.action === "choose" && <button ref={chooseButton} type="button" className="ba-btn primary" disabled={!!busy} onClick={choose}>{busy === "choose" ? "Loading…" : "Choose your profile"}</button>}
            {c.action === "choose" && <button type="button" className="ba-btn" disabled={!!busy} onClick={connect}>Connect another account</button>}
            {c.action === "manage" && <button type="button" className="ba-btn danger-outline" disabled={!!busy} onClick={() => setConfirm(true)}>Disconnect</button>}
          </div>
        )}
      </>
    );
  }
  return (
    <section className="ba-panel rv-google" aria-label="Google reviews">
      {banner && <div className={`ba-banner ${banner.tone}`} role="alert">{banner.text}</div>}
      {body}
      {choices && <ChooseProfile list={choices} complete={complete} onClose={() => setChoices(null)}
        onRefresh={() => { again("unknown"); onLinked(); }}
        onLinked={(m) => { setChoices(null); onNotice(m); again("saved"); onLinked(); }} />}
      {confirm && <ConfirmDisconnect live={s?.live === true} onClose={() => setConfirm(false)}
        onDone={{ businessId: workspace.id, refresh: () => { again("unknown"); onLinked(); },
          done: (m) => { setConfirm(false); onNotice(m); again("saved"); onLinked(); } }} />}
    </section>
  );
}

function ReviewCard({ review, list, workspace, fresh, onChanged, onNotice }) {
  const [text, setText] = useState(review.reply ?? review.draft ?? "");
  const [busy, setBusy] = useState(false);
  const tz = workspace.timezone;
  const [tone, label] = STATUS[review.status] ?? ["", review.status];

  // busy until the answer, the fresh read and the notice are done, so a second click can't change a just-approved
  // reply meanwhile (CodeAnt on #271)
  async function decide(action) {
    setBusy(true);
    try {
      const { data, error } = await supabase.rpc("zella_review_decide", { p_review_id: review.id, p_action: action, p_reply: action === "approve" ? text : null });
      if (error) { onNotice(say(error)); await onChanged(); return; }
      if (data === "copy_and_post") {
        try { await navigator.clipboard.writeText(text); onNotice("Approved and copied. Paste it as your reply on " + (review.site || "the review site") + "."); }
        catch { onNotice("Approved. Copy the reply and post it on " + (review.site || "the review site") + "."); }
      } else if (data === "will_post" || data === "waiting_for_google") onNotice(approvedAfter(data, await fresh(), review));   // never a stale copy (CodeAnt on #271)
      else onNotice(action === "skip" ? "Skipped. No reply will be posted." : "Moved back to To reply.");
      await onChanged();   // the list read again, so the buttons never come back on with the old status
    } finally { setBusy(false); }
  }

  const editable = review.status === "drafted" || review.status === "failed";
  return (
    <li className="rv-card">
      <div className="rv-head">
        <Stars value={review.rating} />
        <strong>{review.author_name || "A customer"}</strong>
        <small>{review.site || (review.provider === "google" ? "Google" : "Other site")}, {formatDay(review.reviewed_at, tz)}</small>
        <Pill tone={tone}>{label}</Pill>
      </div>
      {review.body ? <p className="rv-body">{review.body}</p> : <p className="rv-body muted">No written review, just stars.</p>}
      {review.existing_reply && review.status !== "posted" && (
        <div className="rv-existing"><Icon name="reply" size="sm" /><span>{review.existing_reply}</span></div>
      )}
      {review.status !== "replied_elsewhere" && (
        <div className="rv-reply">
          <label>
            <span>
              {editable ? "Your reply" : "Reply"}
              {editable && review.draft_source === "ai" && <Pill tone="indigo">AI draft</Pill>}
              {editable && review.ai_status === "pending" && <small>, improving the draft…</small>}
            </span>
            <textarea rows={3} maxLength={4000} value={text} readOnly={!editable} onChange={(e) => setText(e.target.value)} />
          </label>
          {postNote(review) && <small className="rv-error">{postNote(review)}</small>}
          <div className="rv-actions">
            {editable && <button type="button" className="ba-btn primary sm" disabled={busy || text.trim().length < 2} onClick={() => decide("approve")}>
              <Icon name="check" size="sm" /><span>{approveLabel(review, list)}</span>
            </button>}
            {(editable || review.status === "approved") && <button type="button" className="ba-btn sm" disabled={busy} onClick={() => decide("skip")}>Don't reply</button>}
            {["skipped", "approved", "failed"].includes(review.status) && <button type="button" className="ba-btn sm" disabled={busy} onClick={() => decide("reopen")}>Edit again</button>}
            {review.posted_at && <small>Posted {timeAgo(review.posted_at)}</small>}
          </div>
        </div>
      )}
    </li>
  );
}

export default function ReviewsPage({ workspace, onNotice }) {
  const [tab, setTab] = useState("drafted");
  const [modal, setModal] = useState(null);
  const { data, error, loading, reload } = useLoad(async () => {
    const { data: result, error: loadError } = await supabase.rpc("zella_reviews_list", { p_business_id: workspace.id, p_status: tab === "all" ? null : tab });
    if (loadError) { if (missing(loadError)) return { missing: true }; throw new Error(say(loadError)); }
    return result;
  }, [workspace.id, tab]);

  // a fresh read for the words after approving (another tab may have changed Google); null when it fails
  async function fresh() {
    const { data: result, error: freshError } = await supabase.rpc("zella_reviews_list", { p_business_id: workspace.id, p_status: null });
    return freshError ? null : result;
  }

  const head = (
    <PageHead crumb="Business growth / Reviews" title="Reviews"
      sub="Each review gets a draft reply. Nothing is posted until you approve it.">
      {!data?.missing && <button type="button" className="ba-btn primary" onClick={() => setModal("add")}><Icon name="add" size="sm" /><span>Add a review</span></button>}
    </PageHead>
  );
  if (data?.missing) {
    return <>{head}<Empty icon="rate_review" title="Reviews aren't set up yet">The Zella Voice team needs to apply its latest database update.</Empty></>;
  }
  const counts = data?.counts ?? {};
  // a figure that didn't load: small words with Try again, never a big "Not available" in number type
  const didntLoad = <small className="ba-kpi-missing">Didn't load. <button type="button" className="ba-link" onClick={reload}>Try again</button></small>;
  return (
    <>
      {head}
      {error && <div className="ba-banner error"><span>{error}</span><button type="button" className="ba-btn sm" onClick={reload}>Try again</button></div>}
      <div className="rv-summary">
        <div><strong>{data ? counts.to_reply ?? 0 : loading ? "…" : didntLoad}</strong><span>To reply</span></div>
        <div><strong>{data ? counts.average ?? (counts.total ? <small className="ba-kpi-missing">Not available</small> : "No ratings yet") : loading ? "…" : didntLoad}</strong><span>Average across all sites</span></div>
        <div><strong>{data ? counts.total ?? 0 : loading ? "…" : didntLoad}</strong><span>Reviews</span></div>
      </div>
      <GoogleCard workspace={workspace} source={data?.source} listFailed={!!error} onNotice={onNotice} onLinked={reload} />
      <Segment value={tab} onChange={setTab} options={TABS} label="Which reviews" />
      <section className="ba-panel ba-gap">
        {loading && !data ? <div className="ba-panel-body"><p className="ba-muted">Loading…</p></div>
          : !(data?.reviews ?? []).length ? (
            <div className="ba-panel-body">
              <Empty icon="rate_review" title={tab === "drafted" ? "No reviews waiting for a reply" : "Nothing here"}>
                {tab === "drafted" ? "New reviews show up here with a reply ready to check." : "Try another tab."}
              </Empty>
            </div>
          ) : (
            <ul className="rv-list">
              {data.reviews.map((r) => (
                <ReviewCard key={`${r.id}-${r.status}-${r.draft_source}`} review={r} list={data} workspace={workspace} fresh={fresh} onChanged={reload} onNotice={onNotice} />
              ))}
            </ul>
          )}
      </section>
      {modal === "add" && <AddReview workspace={workspace} onClose={() => setModal(null)} onSaved={(m) => { setModal(null); onNotice(m); reload(); }} />}
    </>
  );
}
