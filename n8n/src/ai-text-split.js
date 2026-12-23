// Zella Voice - AI Text Replies: the claim's texts, one item each (zella_ai_text_claim returns {items: [...]}).
const out = [];
for (const item of $input.all()) {
  const body = item.json && typeof item.json === 'object' ? item.json : {};
  for (const it of Array.isArray(body.items) ? body.items : []) if (it && it.itemId && it.claimToken) out.push({ json: it });
}
return out;
