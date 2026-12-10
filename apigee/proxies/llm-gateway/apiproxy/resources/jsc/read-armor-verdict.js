// SERVICE : Apigee JavaScript policy
// LAYER   : Guardrails
// WHY     : Turns Model Armor's answer into three flow variables the proxy branches on:
//             armor.matchState  MATCH_FOUND | NO_MATCH_FOUND | ERROR
//             armor.filters     which filters matched, e.g. "pi_and_jailbreak,sdp"
//             armor.error       "true" if Model Armor could not be asked (→ fail closed, 503)
//
// Model Armor response shape (abridged):
//   { "sanitizationResult": { "filterMatchState": "MATCH_FOUND",
//       "filterResults": { "pi_and_jailbreak": { ... "matchState": "MATCH_FOUND" ... }, ... } } }

var status = context.getVariable("armorResponse.status.code");

if (String(status) !== "200") {
  context.setVariable("armor.error", "true");
  context.setVariable("armor.matchState", "ERROR");
  context.setVariable("armor.errorDetail", "Model Armor HTTP status " + status);
} else {
  try {
    var result = JSON.parse(context.getVariable("armorResponse.content")).sanitizationResult || {};
    context.setVariable("armor.matchState", result.filterMatchState || "UNKNOWN");

    var hits = [];
    var filterResults = result.filterResults || {};
    for (var name in filterResults) {
      if (JSON.stringify(filterResults[name]).indexOf('"MATCH_FOUND"') >= 0) {
        hits.push(name);
      }
    }
    context.setVariable("armor.filters", hits.join(","));
  } catch (e) {
    context.setVariable("armor.error", "true");
    context.setVariable("armor.matchState", "ERROR");
    context.setVariable("armor.errorDetail", "Unreadable Model Armor response");
  }
}
