// Zella Voice - Message Sender: what Telnyx's answer to one text means. Only its status and its error code are kept.
__TELNYX_RESULT__
const claim = $('Plan').item.json.claim;
const t = telnyxResult($json);
const end = (p_result, more) => ({ json: { finish: { ...claim, p_result, ...more } } });
if (t.ok) return end('sent', { p_external_id: t.update.p_external_id });
if (t.hold) return end('unknown', { p_error: t.hold });   // it may have gone: never sent again by itself (ARC-4)
if (t.blocked) return end('blocked', { p_error: t.error });
if (t.status === 429) return end('retry', { p_error: t.error, p_minutes: 5 });   // a rate limit took nothing
return end('refused', { p_error: t.error });
