// Zella Voice - Text Suggestions: read the AI's answer. The database checks it again and only saves it for a person.
const plan = $('Plan suggestion').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const report = (outcome) => ({ json: { report: { p_item_id: plan.itemId, p_claim_token: plan.claimToken, p_outcome: outcome } } });
if (!(status >= 200 && status < 300) || !Array.isArray(b.content)) return report({ kind: 'failed', why: 'ai_unavailable' });
const text = b.content.filter((c) => c && c.type === 'text').map((c) => c.text).join('');
let d;
try { d = JSON.parse(text.replace(/^```(?:json)?\s*|\s*```$/g, '').trim()); } catch (e) { return report({ kind: 'failed', why: 'unreadable' }); }
if (d && d.kind === 'none') return report({ kind: 'none' });
const words = d && d.kind === 'suggestion' && typeof d.text === 'string' ? d.text.replace(/\s+/g, ' ').trim() : '';
if (!words) return report({ kind: 'failed', why: 'empty' });
// longer than a suggestion may be: never cut in the middle, so none
return report(words.length > 300 ? { kind: 'none' } : { kind: 'suggestion', text: words });
