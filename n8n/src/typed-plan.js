// Zella Voice - Message Sender: one claimed message. Its claim goes with every call about it, so a late or repeated one changes nothing.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const j = $json || {};
if (!['sms', 'email'].includes(j.channel) || !uuid.test(String(j.message_id)) || !uuid.test(String(j.business_id)) || typeof j.claim_token !== 'string' || !j.claim_token) return { json: { claim: null } };
return { json: { claim: { p_channel: j.channel, p_message_id: j.message_id, p_business_id: j.business_id, p_claim_token: j.claim_token } } };
