// Zella Voice - Review Replies: the review as Google shows it now, read again just before the final check (owner P3 on
// #270). Google may not change a review's update time when the owner replies on Google, so the fetch can't be trusted to
// have seen it. clear: no reply yet, the worker goes on to the final check. replied: a reply is already there (ours from
// an earlier try whose answer was lost, or the owner's own); never posted over it, the database records which
// (zella_review_post_found_reply). failed: the review couldn't be read (an error, a timeout, an unexpected answer); not
// posted this time, a failed attempt (zella_review_post_not_sent 'review'). Only the reply's words are kept.
// The answer must name the planned review of the planned location ("accounts/<a>/locations/<l>/reviews/<id>"): one that
// doesn't may be another review's (item pairing gone wrong), so nothing is taken from it and it counts as failed
// (tenant review of #270); the database checks the same name before it records a reply found.
let want = null;
try { want = $('Plan post').item.json.review_name; } catch (e) { want = null; }
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' && !Array.isArray($json.body) ? $json.body : null;
const failed = { json: { state: 'failed', existing_reply: null, status: Number.isFinite(status) ? status : null, name: null } };
if (!(status === 200) || !b || typeof want !== 'string' || !want || b.name !== want) return failed;
const said = b.reviewReply && typeof b.reviewReply === 'object' && typeof b.reviewReply.comment === 'string' ? b.reviewReply.comment.trim() : '';
if (said) return { json: { state: 'replied', existing_reply: said.slice(0, 4096), status, name: want } };
return { json: { state: 'clear', existing_reply: null, status, name: want } };
