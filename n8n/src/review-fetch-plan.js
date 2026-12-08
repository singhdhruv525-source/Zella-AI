// Zella Voice - Review Replies: the Google Business Profile address for one connected location. Only numeric ids chosen by
// the business's owner ever reach the URL. Every fetch starts from the newest reviews (50 a page, updated first) and
// pages back only until it meets reviews already read: the claim's seen_until, the newest update time the database has
// read for this link (backend review of #270). No page token is ever kept between fetches.
const s = $json || {};
const ok = (v) => typeof v === 'string' && /^[0-9]{1,30}$/.test(v);
if (!ok(s.account_id) || !ok(s.location_id) || typeof s.business_id !== 'string') return { json: { skip: true } };
// the claim the database gave for this fetch: the key request names it, and the database hands the token only for it
const claim = typeof s.claim === 'string' && s.claim ? s.claim : null;
const seen_until = typeof s.seen_until === 'string' && /^\d{4}-\d{2}-\d{2}T/.test(s.seen_until) && Number.isFinite(Date.parse(s.seen_until)) ? s.seen_until : null;
const base_url = 'https://mybusiness.googleapis.com/v4/accounts/' + s.account_id + '/locations/' + s.location_id + '/reviews?pageSize=50&orderBy=updateTime%20desc';
return { json: { skip: false, business_id: s.business_id, claim, account_id: s.account_id, location_id: s.location_id, seen_until, base_url, url: base_url } };
