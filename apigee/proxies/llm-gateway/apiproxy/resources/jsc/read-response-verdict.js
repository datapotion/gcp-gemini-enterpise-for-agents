var status = context.getVariable("armorRespResult.status.code");

if (String(status) !== "200") {
  context.setVariable("armorResp.error", "true");          // Model Armor unreachable → fail closed
  context.setVariable("armorResp.matchState", "ERROR");
} else {
  try {
    var result = JSON.parse(context.getVariable("armorRespResult.content")).sanitizationResult || {};
    context.setVariable("armorResp.matchState", result.filterMatchState || "UNKNOWN");

    var hits = [];
    var filterResults = result.filterResults || {};
    for (var name in filterResults) {                        // Python: for name in filterResults:
      if (JSON.stringify(filterResults[name]).indexOf('"MATCH_FOUND"') >= 0) {
        hits.push(name);
      }
    }
    context.setVariable("armorResp.filters", hits.join(","));
  } catch (e) {                                             // Python: except Exception:
    context.setVariable("armorResp.error", "true");
    context.setVariable("armorResp.matchState", "ERROR");
  }
}