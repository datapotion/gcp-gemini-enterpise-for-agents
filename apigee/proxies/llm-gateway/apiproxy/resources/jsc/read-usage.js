// SERVICE : Apigee JavaScript policy
// LAYER   : Monitoring / cost
// WHY     : Every model response reports token usage. This script copies it
//             1. into FLOW VARIABLES (llm.tokens.*), which ML-UsageLog writes to Cloud Logging
//                after the response is sent: the per-team token record behind chargeback (Phase 8)
//             2. into RESPONSE HEADERS, so a caller can see the cost of its own call (Phase 4)
//           Phase 8 change: this now runs RIGHT AFTER the model answers, BEFORE the response
//           guardrail. Before, it ran last, so a blocked response (RF-ResponseBlocked) skipped it:
//           the model had used the tokens, but nobody recorded them.
//             gemini : usageMetadata.promptTokenCount / candidatesTokenCount / totalTokenCount
//             openai : usage.prompt_tokens / completion_tokens / total_tokens

function readTokenUsage(responseBody, api) {
  if (api === "openai") {
    var usage = responseBody.usage || {};
    return {
      prompt: usage.prompt_tokens || 0,
      completion: usage.completion_tokens || 0,
      total: usage.total_tokens || 0
    };
  }
  var metadata = responseBody.usageMetadata || {};
  return {
    prompt: metadata.promptTokenCount || 0,
    completion: metadata.candidatesTokenCount || 0,
    total: metadata.totalTokenCount || 0
  };
}

function millisecondsBetween(startVariable, endVariable) {
  var start = Number(context.getVariable(startVariable));
  var end = Number(context.getVariable(endVariable));
  return (start > 0 && end > 0) ? String(end - start) : "0";
}

var api = context.getVariable("llm.api");
var tokens = { prompt: 0, completion: 0, total: 0 };
try {
  tokens = readTokenUsage(JSON.parse(context.getVariable("response.content") || "{}"), api);
} catch (e) {
  // Non-JSON or error body from the backend: record zero tokens, leave the body untouched.
}

// 1. For the usage log (ML-UsageLog, PostClientFlow).
context.setVariable("llm.tokens.prompt", String(tokens.prompt));
context.setVariable("llm.tokens.completion", String(tokens.completion));
context.setVariable("llm.tokens.total", String(tokens.total));
// How long the MODEL took (Apigee -> Gemini -> Apigee), apart from the gateway's own work.
context.setVariable("llm.target.latency_ms",
  millisecondsBetween("target.sent.start.timestamp", "target.received.end.timestamp"));

// 2. For the caller.
context.setVariable("response.header.x-llm-tokens-prompt", String(tokens.prompt));
context.setVariable("response.header.x-llm-tokens-total", String(tokens.total));
context.setVariable("response.header.x-llm-api", api);
context.setVariable("response.header.x-llm-model", context.getVariable("llm.model"));
context.setVariable("response.header.x-llm-app", context.getVariable("developer.app.name"));
