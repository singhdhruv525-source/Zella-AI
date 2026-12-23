// Zella Voice - Email Sender: turn the provider's answer into the message update and the reminder result.
// The provider's response text is never stored, only its status and a short error name. A mailbox that refused for its
// daily limit or its sign in goes to zella_business_email_mailbox_refused: the reminder is due again at once, without
// using up a try, and goes out through the fallback (sql/zella_business_email.sql).
// A rate limit (429) is no refusal of this email: the same email waits 30 minutes (D-129, resend-unsure.js). After a refusal
// the reminder waits the database's usual 10 minutes.
__MAILBOX_RESULT__
__RESEND_UNSURE__
__EMAIL_UNSURE__
__EMAIL_SEND_RESULT__
// refused by the database's last check: the message is already marked blocked, so only the item is finished
if ($json.mailbox_fail === 'blocked') return { json: { reminder_id: prev.reminder_id, hold: true, finish: { rpc: 'zella_skip_reminder', body: { p_reminder_id: prev.reminder_id, p_reason: $json.blocked } } } };
// no clear answer: no message update. Resend: it stays waiting under its key, or is held on a 409 that says the key had another
// email (resend-unsure.js); the business's mailbox: held (ARC-4)
if (unsure) return { json: { reminder_id: prev.reminder_id, hold: true, finish: emailUnsure(prev, prev.message_id, unsure.hold, unsure.reason, unsure.retry) } };

return {
  json: {
    reminder_id: prev.reminder_id,
    update: { p_id: prev.message_id, p_status: ok ? 'sent' : 'failed', p_external_id: externalId, p_error: error },
    finish: refused ? { rpc: 'zella_business_email_mailbox_refused', body: { p_message_id: prev.message_id, p_reason: refused } }
      : { rpc: 'zella_complete_reminder', body: ok ? { p_reminder_id: prev.reminder_id, p_ok: true }
        : { p_reminder_id: prev.reminder_id, p_ok: false, p_error: error } },
  },
};
