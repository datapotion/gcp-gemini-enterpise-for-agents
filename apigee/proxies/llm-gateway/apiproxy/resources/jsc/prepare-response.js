// SERVICE : Apigee JavaScript policy (ES5)
// LAYER   : Guardrails
// WHY     : Pull the answer text out of the model's response and wrap it for Model Armor.
//           Handles both APIs (llm.api is set by the request-side JS):
//             gemini : candidates[0].content.parts[].text   (skipping "thought" parts)
//             openai : choices[0].message.content          (string, or a list of text parts)

var body = {};
try {
  body = JSON.parse(context.getVariable("response.content") || "{}");
} catch (e) {
  body = {};
}

var texts = [];
if (context.getVariable("llm.api") === "openai") {
  var msg = (body.choices && body.choices[0] && body.choices[0].message) || {};
  if (typeof msg.content === "string") {
    texts.push(msg.content);
  } else if (msg.content && msg.content.length) {
    for (var j = 0; j < msg.content.length; j++) {
      if (msg.content[j].type === "text" && msg.content[j].text) {
        texts.push(msg.content[j].text);
      }
    }
  }
  // A tool call has no text: nothing to check until the model writes its final answer.
} else {
  var parts = (body.candidates && body.candidates[0] && body.candidates[0].content &&
               body.candidates[0].content.parts) || [];
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].text && !parts[i].thought) {   // skip the model's internal "thinking" parts
      texts.push(parts[i].text);
    }
  }
}
var text = texts.join("\n");

// No text (a tool call, or the model refused on its own) → don't call Model Armor at all.
context.setVariable("armorResp.hasText", text.length > 0 ? "true" : "false");
context.setVariable("armorResp.body", JSON.stringify({ modelResponseData: { text: text } }));
