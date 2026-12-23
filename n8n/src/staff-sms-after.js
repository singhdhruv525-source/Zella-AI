// Zella Voice - Staff Texts: turn Telnyx's answer into the message update. Only the status and an error code are kept.
__TELNYX_RESULT__
const plan = $('Plan').item.json;
const t = telnyxResult($json);
// no clear answer: marked unknown with one alert (zella_hold_staff_text, sql/zella_text_unknown.sql), never failed (ARC-4)
if (t.hold) return { json: { hold: { p_message_id: plan.message_id, p_reason: t.hold } } };
// a rate limit took nothing: the database has the same text sent again in 30 minutes, at most twice in all like a reminder
if (t.status === 429 && !t.blocked) return { json: { retry: { p_message_id: plan.message_id, p_reason: t.error } } };
return { json: { update: { p_id: plan.message_id, ...t.update } } };
