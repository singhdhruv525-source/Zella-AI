// Zella Voice - Staff Texts: turn Telnyx's answer into the message update. Only the status and an error code are kept.
__TELNYX_RESULT__
const plan = $('Plan').item.json;
return { json: { update: { p_id: plan.message_id, ...telnyxResult($json).update } } };
