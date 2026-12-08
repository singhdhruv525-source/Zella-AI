// Zella Voice - Review Replies: the review as Google shows it now, read again just before the final check (owner P3 on
// #270). Google may not change a review's update time when the owner replies on Google, so the fetch can't be trusted to
// have seen it. clear: no reply yet, the worker goes on to the final check. replied: a reply is already there (ours from
// an earlier try whose answer was lost, or the owner's own); never posted over it, the database records which
// (zella_review_post_found_reply). failed: the review couldn't be read (an error, a timeout, an unexpected answer); not
// posted this time, a failed attempt (zella_review_post_not_sent 'review'). Only the reply's words are kept.
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' && !Array.isArray($json.body) ? $json.body : null;
if (!(status === 200) || !b) return { json: { state: 'failed', existing_reply: null, status: Number.isFinite(status) ? status : null } };
const said = b.reviewReply && typeof b.reviewReply === 'object' && typeof b.reviewReply.comment === 'string' ? b.reviewReply.comment.trim() : '';
if (said) return { json: { state: 'replied', existing_reply: said.slice(0, 4096), status } };
return { json: { state: 'clear', existing_reply: null, status } };
