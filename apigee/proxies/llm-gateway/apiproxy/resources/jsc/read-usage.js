// SERVICE : Apigee JavaScript policy
// LAYER   : Monitoring / cost
// WHY     : Every model response reports token usage. Copying it into response headers makes
//           cost visible per call; Phase 8 turns this into per-team token quotas and chargeback.
//             gemini : usageMetadata.promptTokenCount / totalTokenCount
//             openai : usage.prompt_tokens / total_tokens

try {
  var body = JSON.parse(context.getVariable("response.content") || "{}");
  var prompt = 0;
  var total = 0;
  if (context.getVariable("llm.api") === "openai") {
    var u = body.usage || {};
    prompt = u.prompt_tokens || 0;
    total = u.total_tokens || 0;
  } else {
    var m = body.usageMetadata || {};
    prompt = m.promptTokenCount || 0;
    total = m.totalTokenCount || 0;
  }
  context.setVariable("response.header.x-llm-tokens-prompt", String(prompt));
  context.setVariable("response.header.x-llm-tokens-total", String(total));
} catch (e) {
  // Non-JSON or error response: leave the body untouched, just skip the headers.
}

context.setVariable("response.header.x-llm-api", context.getVariable("llm.api"));
context.setVariable("response.header.x-llm-model", context.getVariable("llm.model"));
context.setVariable("response.header.x-llm-app", context.getVariable("developer.app.name"));
