// Zella Voice - Message Sender: what the answer to one email means, through Resend or the business's own mailbox. The provider's text
// is never kept, only its status and a short name.
__MAILBOX_RESULT__
__RESEND_UNSURE__
__EMAIL_SEND_RESULT__
const claim = $('Plan').item.json.claim;
const end = (p_result, more = {}) => ({ json: { finish: { ...claim, p_result, ...more } } });
if ($json.mailbox_fail === 'blocked') return end('settled');   // opted out at the last check: the database wrote it
if ($json.mailbox_fail === 'token_failed') return end('retry', { p_error: error, p_minutes: 5 });   // no sign in, so nothing was sent
if (unsure) return end(unsure.hold ? 'unknown' : 'again', { p_error: unsure.reason, p_minutes: unsure.retry });
if (ok) return end('sent', { p_external_id: externalId });
if (refused) return end('mailbox', { p_error: refused });
return end('refused', { p_error: error });
