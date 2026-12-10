// SERVICE : Apigee JavaScript policy
// LAYER   : Monitoring / cost
// WHY     : Gemini reports token usage in every response (usageMetadata). Copying it into
//           response headers makes cost visible per call; Phase 8 turns this into
//           per-team token quotas and chargeback.

try {
  var usage = JSON.parse(context.getVariable("response.content") || "{}").usageMetadata || {};
  context.setVariable("response.header.x-llm-tokens-prompt", String(usage.promptTokenCount || 0));
  context.setVariable("response.header.x-llm-tokens-total", String(usage.totalTokenCount || 0));
} catch (e) {
  // Non-JSON or error response: leave the body untouched, just skip the headers.
}

context.setVariable("response.header.x-llm-model", context.getVariable("llm.model"));
context.setVariable("response.header.x-llm-app", context.getVariable("developer.app.name"));
