// Zella Voice - Admin Alerts: report the provider's answer. Only the status and a short error name are kept.
__RESEND_UNSURE__
const prev = $('Read start').item.json;
const unsure = resendUnsure($json, prev.again === true);
if (unsure) return { json: { finish: { rpc: 'zella_admin_alert_email_unsure', body: { p_id: prev.send_id, p_hold: unsure.hold, p_reason: unsure.reason, p_retry_in_minutes: unsure.retry } } } };
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const ok = status >= 200 && status < 300 && !!b.id;
const name = typeof b.name === 'string' && /^[a-z_]{1,40}$/.test(b.name) ? ' (' + b.name + ')' : '';
return {
  json: {
    finish: { rpc: 'zella_finish_admin_alert_email', body: { p_ids: prev.ids, p_ok: ok, p_error: ok ? null : 'The email provider returned ' + status + name + '.' } },
  },
};
