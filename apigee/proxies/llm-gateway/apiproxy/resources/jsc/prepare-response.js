// Pull the answer text out of Gemini's response and wrap it for Model Armor.
// Python: body = json.loads(response.content)
var body = JSON.parse(context.getVariable("response.content") || "{}");

// Python: parts = body["candidates"][0]["content"]["parts"]  (or [] if anything is missing)
var parts = (body.candidates && body.candidates[0] && body.candidates[0].content &&
             body.candidates[0].content.parts) || [];

var texts = [];
for (var i = 0; i < parts.length; i++) {
  if (parts[i].text && !parts[i].thought) {   // skip the model's internal "thinking" parts
    texts.push(parts[i].text);
  }
}
var text = texts.join("\n");

// Hint 4 handled: no text (e.g. Gemini refused on its own) → don't call Model Armor at all.
context.setVariable("armorResp.hasText", text.length > 0 ? "true" : "false");
context.setVariable("armorResp.body", JSON.stringify({ modelResponseData: { text: text } }));