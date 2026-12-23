// Zella Voice - Review Replies: tell the database whether Google accepted the reply (it retries up to 5 times), for the
// claim that passed the final check only (zella_review_post_result_for; CodeAnt P2 on #267). A plan with no claim sends
// none, and the database call then fails closed (it needs the claim).
const plan = $('Plan post').item.json;
const status = Number($json.statusCode);
return { json: { record: { p_review_id: plan.review_id, ...(plan.claim ? { p_claim: plan.claim } : {}), p_status_code: Number.isFinite(status) ? status : null } } };
