// Zella Voice - AI Text Replies: the tool's result goes back to the AI once, for the final answer (no more tools).
const plan = $('Plan reply').item.json;
const read = $('Read answer').item.json;
const status = Number($json.statusCode);
const result = status >= 200 && status < 300 ? $json.body : { ok: false, status: 'tool_failed' };
const request = { ...plan.request, tools: undefined,
  messages: [...plan.request.messages, { role: 'assistant', content: read.assistant },
    { role: 'user', content: [{ type: 'tool_result', tool_use_id: read.toolUseId, content: JSON.stringify(result).slice(0, 8000) },
      { type: 'text', text: 'Now answer with the JSON only. No more tools.' }] }] };
delete request.tools;
return { json: { request } };
