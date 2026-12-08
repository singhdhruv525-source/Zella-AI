// Zella Voice - Review Replies: post exactly the reply the owner approved, on exactly that Google review, for the business
// whose own Google sign-in will be used (D-87: its token is asked for by business_id, never a shared login). The claim
// the database gave goes to its final check, so a worker whose claim timed out and was taken again never posts.
const r = $json || {};
const num = (v) => typeof v === 'string' && /^[0-9]{1,30}$/.test(v);
if (!r.review_id || typeof r.business_id !== 'string' || !r.business_id || !num(r.account_id) || !num(r.location_id) || typeof r.external_id !== 'string' || !/^[A-Za-z0-9_-]{1,300}$/.test(r.external_id)
    || typeof r.reply !== 'string' || r.reply.length < 2 || r.reply.length > 4000 || typeof r.claim !== 'string' || !r.claim) return { json: { skip: true, review_id: r.review_id || null } };
// review_url: the review itself, read again just before posting, so a review that already has a reply is not posted
// review_name: Google's name of that review, which its answer must carry (tenant review of #270)
const review_name = 'accounts/' + r.account_id + '/locations/' + r.location_id + '/reviews/' + r.external_id;
const review_url = 'https://mybusiness.googleapis.com/v4/' + review_name;
return { json: { skip: false, review_id: r.review_id, business_id: r.business_id, claim: r.claim, body: { comment: r.reply },
  review_name, review_url, url: review_url + '/reply' } };
