// Zella Voice - Review Replies: the Google Business Profile address for one connected location. Only numeric ids chosen by
// the business's owner ever reach the URL. Reviews are read newest-first, 50 a page, up to 4 pages a fetch (CodeAnt on
// #270); the fetch starts where the last one stopped (the claim's page_token, Google's own nextPageToken, sent encoded),
// or from the newest when there is none or it can't be used.
const s = $json || {};
const ok = (v) => typeof v === 'string' && /^[0-9]{1,30}$/.test(v);
if (!ok(s.account_id) || !ok(s.location_id) || typeof s.business_id !== 'string') return { json: { skip: true } };
// the claim the database gave for this fetch: the key request names it, and the database hands the token only for it
const claim = typeof s.claim === 'string' && s.claim ? s.claim : null;
const base_url = 'https://mybusiness.googleapis.com/v4/accounts/' + s.account_id + '/locations/' + s.location_id + '/reviews?pageSize=50&orderBy=updateTime%20desc';
const tok = typeof s.page_token === 'string' && s.page_token.length >= 1 && s.page_token.length <= 2048 && !/[\u0000-\u001f\u007f]/.test(s.page_token) ? s.page_token : null;
return { json: { skip: false, business_id: s.business_id, claim, base_url, url: tok ? base_url + '&pageToken=' + encodeURIComponent(tok) : base_url } };
