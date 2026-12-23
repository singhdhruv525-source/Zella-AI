// Zella Voice - Connection Tests: one claimed provider name in, a clean provider name out.
// Only the four providers this workflow checks pass (Anthropic since 16 Dec 2026; Stripe, Cartesia and ElevenLabs are
// checked by the server, owner-provision-business provider_check); anything else is dropped so a bad row can never choose where a request goes.
const p = String($json.provider || '');
if (!['telnyx', 'vapi', 'resend', 'anthropic'].includes(p)) return { json: { provider: null } };
return { json: { provider: p } };
