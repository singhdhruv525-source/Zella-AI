// Zella Voice - Review Replies: keep only what the database stores from Google's answer (who, stars, text, when, any reply
// already there). Anything unexpected is dropped; a failed request is reported as a failure.
// Paging (CodeAnt on #270): up to 4 pages of 50 a fetch. While Google names a next page and fewer than 4 were read, the
// next page's address goes back to "Reviews page"; then the reviews read so far go to the database with where this
// fetch stopped (p_next_page, Google's nextPageToken), and the next fetch carries on from there. A token seen before or
// one that can't be used ends the fetch (the next one starts from the newest). A failed page reports the failure and
// keeps nothing from this run, for this claim only (zella_review_ingest_for).
const plan = $('Plan fetch').item.json;
const MAX_PAGES = 4;
let state = null;
try { state = $('Reviews page').item.json; } catch (e) { state = null; }
// only the state of this fetch's own claim
if (!state || state.claim !== plan.claim || !Array.isArray(state.items)) state = { pages: 0, items: [], seen: [] };
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' && !Array.isArray($json.body) ? $json.body : {};
const STARS = { ONE: 1, TWO: 2, THREE: 3, FOUR: 4, FIVE: 5 };
const str = (v, n) => (typeof v === 'string' ? v.slice(0, n) : null);
const record = (fields) => ({ json: { record: { p_business_id: plan.business_id, p_claim: plan.claim, ...fields } } });
if (!(status >= 200 && status < 300)) return record({ p_status_code: Number.isFinite(status) ? status : null, p_items: null, p_next_page: null });
const items = state.items.concat((Array.isArray(b.reviews) ? b.reviews : []).slice(0, 50).map((r) => {
  const o = r && typeof r === 'object' ? r : {};
  return {
    external_id: str(o.reviewId, 300),
    author_name: str(o.reviewer && o.reviewer.displayName, 120),
    rating: STARS[o.starRating] || null,
    body: str(o.comment, 5000),
    reviewed_at: str(o.createTime, 40),
    existing_reply: str(o.reviewReply && o.reviewReply.comment, 4096),
  };
}).filter((x) => x.external_id && /^[A-Za-z0-9_-]+$/.test(x.external_id) && x.rating)).slice(0, 200);
const pages = (Number(state.pages) || 0) + 1;
const seen = Array.isArray(state.seen) ? state.seen : [];
const t = b.nextPageToken;
const next = typeof t === 'string' && t.length >= 1 && t.length <= 2048 && !/[\u0000-\u001f\u007f]/.test(t) && !seen.includes(t) ? t : null;
if (next && pages < MAX_PAGES) {
  return { json: { record: null, claim: plan.claim, next_url: plan.base_url + '&pageToken=' + encodeURIComponent(next), access_token: state.access_token,
    pages, items, seen: seen.concat([next]) } };
}
return record({ p_status_code: status, p_items: items, p_next_page: next });
