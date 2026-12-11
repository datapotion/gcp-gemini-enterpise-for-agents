// SERVICE : Apigee JavaScript policy (runs inside the gateway; ES5 / Rhino — no arrow functions)
// LAYER   : Gateway
// WHY     : Gemini-native route (/generate). Reads the Gemini-format request body, collects the
//           USER's text (what Model Armor must check), and decides which model to call:
//             1. the API product's custom attribute "model" (set per product / plan), else
//             2. the gateway default from gateway.properties.
//           The OpenAI-format twin is prepare-chat-request.js.

var body = {};
try {
  body = JSON.parse(context.getVariable("request.content") || "{}");
} catch (e) {
  body = {};
}

var texts = [];
(body.contents || []).forEach(function (content) {
  if (content.role && content.role !== "user") {
    return; // only check what the user wrote, not earlier model turns
  }
  (content.parts || []).forEach(function (part) {
    if (part.text) {
      texts.push(part.text);
    }
  });
});

var prompt = texts.join("\n");
context.setVariable("llm.api", "gemini");
context.setVariable("llm.userPrompt", prompt);
context.setVariable("armor.body", JSON.stringify({ userPromptData: { text: prompt } }));

var productModel = context.getVariable("verifyapikey.VA-VerifyKey.apiproduct.model");
context.setVariable("llm.model", productModel || context.getVariable("propertyset.gateway.default_model"));
