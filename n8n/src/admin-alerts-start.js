// Zella Voice - Admin Alerts: read what zella_admin_alert_email_begin froze: the digest and its key come from the database,
// so a digest tried again is the same email under the same key (ARC-4, sql/zella_email_same_key.sql).
const plan = $('Plan').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
if (status >= 200 && status < 300 && b.id && b.key && b.request && typeof b.request === 'object') {
  return { json: { send_id: b.id, ids: Array.isArray(b.ids) ? b.ids : plan.ids, again: !!plan.send_id, key: String(b.key), resend: b.request, finish: null } };
}
// nothing was sent: a digest handed back stays waiting, a new one goes back to the alerts
return { json: { finish: plan.send_id ? { rpc: 'zella_admin_alert_email_unsure', body: { p_id: plan.send_id, p_hold: false, p_reason: 'The database call' + (status ? ' returned ' + status : ' gave no answer') + '.', p_retry_in_minutes: 15 } }
  : { rpc: 'zella_finish_admin_alert_email', body: { p_ids: plan.ids, p_ok: false, p_error: 'The database call zella_admin_alert_email_begin' + (status ? ' returned ' + status : ' gave no answer') + '.' } } } };
