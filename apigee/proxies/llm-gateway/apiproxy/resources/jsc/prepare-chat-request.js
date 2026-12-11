// SERVICE : Apigee JavaScript policy (ES5 / Rhino: no let/const, no arrow functions)
// LAYER   : Gateway
// WHY     : OpenAI Chat Completions format → the same variables the Gemini route sets, so the
//           SAME guardrail steps (SC-ModelArmorPrompt, verdict, faults) work for both APIs.
//
// OpenAI request shape (abridged):
//   { "model": "...", "stream": false,
//     "messages": [ {"role": "system", "content": "..."},
//                   {"role": "user",   "content": "..."  OR  [{"type":"text","text":"..."}]},
//                   {"role": "assistant", ...}, {"role": "tool", ...} ],
//     "tools": [...] }

var body = {};
try {
  body = JSON.parse(context.getVariable("request.content") || "{}");
} catch (e) {
  body = {};
}

// 1. Collect what the USER wrote (Python: [m["content"] for m in messages if m["role"] == "user"]).
//    Tool results and earlier model turns are not checked here.
var texts = [];
var messages = body.messages || [];
for (var i = 0; i < messages.length; i++) {
  var m = messages[i];
  if (m.role !== "user") {
    continue;
  }
  if (typeof m.content === "string") {
    texts.push(m.content);
  } else if (m.content && m.content.length) {          // list of parts
    for (var j = 0; j < m.content.length; j++) {
      if (m.content[j].type === "text" && m.content[j].text) {
        texts.push(m.content[j].text);
      }
    }
  }
}
var prompt = texts.join("\n");
context.setVariable("llm.api", "openai");
context.setVariable("llm.userPrompt", prompt);
context.setVariable("armor.body", JSON.stringify({ userPromptData: { text: prompt } }));

// 2. The gateway decides the model: API product attribute "model", else the gateway default.
//    Whatever the client asked for is recorded, then overwritten.
var model = context.getVariable("verifyapikey.VA-VerifyKey.apiproduct.model") ||
            context.getVariable("propertyset.gateway.default_model");
context.setVariable("llm.model", model);
context.setVariable("llm.requestedModel", String(body.model || ""));
body.model = "google/" + model;              // Agent Platform's OpenAI endpoint wants "google/<id>"

// 3. Streaming is refused (RF-StreamingNotSupported): the response guardrail needs the full answer.
context.setVariable("llm.stream", body.stream === true ? "true" : "false");

context.setVariable("request.content", JSON.stringify(body));
