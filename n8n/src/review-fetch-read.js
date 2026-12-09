// Zella Voice - Review Replies: keep only what the database stores from Google's answer (who, stars, text, when, any reply
// already there). Anything unexpected is dropped; a failed request is reported as a failure.
// Only for this fetch's own claim (tenant review of #270): the page state paired with this item must be this claim's.
// If it isn't (item pairing gone wrong with several businesses in one run), or there is none for a page Google answered,
// the page may be another business's: nothing from it is kept, and a failed fetch is reported for this claim. Only
// reviews that name this location ("accounts/<account>/locations/<location>/reviews/<id>") are kept; the database
// checks the same (zella_review_ingest_for).
// Paging (CodeAnt and backend review of #270): newest first, at most 4 pages of 50. The fetch ends at the last page, at a
// page that reaches reviews already read (updated at or before the plan's seen_until), at a token seen before in this
// fetch or one that can't be used, or at the fourth page. Stopped at the fourth page with more left, it hands where it
// stopped (p_next_page) to the database, which on a regular fetch carries on from there at once, so nothing is skipped
// (owner P3 on #270). A call that failed or timed out (the node goes on with the error) is a failed fetch.
const plan = $('Plan fetch').item.json;
const MAX_PAGES = 4;
let state = null;
try { state = $('Reviews page').item.json; } catch (e) { state = null; }
const status = Number($json.statusCode);
const record = (fields) => ({ json: { record: { p_business_id: plan.business_id, p_claim: plan.claim, ...fields } } });
const failed = (code) => record({ p_status_code: code, p_items: null, p_next_page: null });
if (!(status >= 200 && status < 300)) return failed(Number.isFinite(status) ? status : null);
if (!state || !plan.claim || state.claim !== plan.claim || !Array.isArray(state.items)) return failed(null);
const b = $json.body && typeof $json.body === 'object' && !Array.isArray($json.body) ? $json.body : {};
const STARS = { ONE: 1, TWO: 2, THREE: 3, FOUR: 4, FIVE: 5 };
const str = (v, n) => (typeof v === 'string' ? v.slice(0, n) : null);
const where = 'accounts/' + plan.account_id + '/locations/' + plan.location_id + '/reviews/';
const list = (Array.isArray(b.reviews) ? b.reviews : []).slice(0, 50).map((r) => (r && typeof r === 'object' ? r : {}));
const items = state.items.concat(list.map((o) => ({
  external_id: str(o.reviewId, 300),
  name: str(o.name, 400),
  author_name: str(o.reviewer && o.reviewer.displayName, 120),
  rating: STARS[o.starRating] || null,
  body: str(o.comment, 5000),
  reviewed_at: str(o.createTime, 40),
  update_time: str(o.updateTime, 40),
  existing_reply: str(o.reviewReply && o.reviewReply.comment, 4096),
})).filter((x) => x.external_id && /^[A-Za-z0-9_-]+$/.test(x.external_id) && x.rating && x.name === where + x.external_id)).slice(0, 200);
const pages = (Number(state.pages) || 0) + 1;
const seen = Array.isArray(state.seen) ? state.seen : [];
const known = plan.seen_until ? Date.parse(plan.seen_until) : NaN;
const reachedKnown = Number.isFinite(known) && list.some((o) => typeof o.updateTime === 'string' && Date.parse(o.updateTime) <= known);
const t = b.nextPageToken;
const next = typeof t === 'string' && t.length >= 1 && t.length <= 2048 && !/[\u0000-\u001f\u007f]/.test(t) && !seen.includes(t) ? t : null;
if (next && !reachedKnown && pages < MAX_PAGES) {
  return { json: { record: null, claim: plan.claim, next_url: plan.base_url + '&pageToken=' + encodeURIComponent(next), access_token: state.access_token,
    pages, items, seen: seen.concat([next]) } };
}
return record({ p_status_code: status, p_items: items, p_next_page: next && !reachedKnown ? next : null });
