# ADR-008: The LLM gateway exposes an OpenAI-compatible API

**Status:** Accepted — 2026-12-11

## Context
Phase 4's gateway has its own API (`POST /v1/llm/generate`, key in `x-api-key`). No standard client
knows that shape, so each agent would need a custom model adapter (~40 lines tied to ADK internals,
no streaming, copied into every agent, or published as an internal SDK).

## Decision
- Add `POST /v1/llm/chat/completions` in the **OpenAI Chat Completions** format, with the key as
  `Authorization: Bearer <key>`. Agents use ADK's `LiteLlm` (or any OpenAI-compatible client) with
  only `api_base` and `api_key` set.
- Backend: Agent Platform's own OpenAI-compatible endpoint
  (`/v1/projects/<p>/locations/global/endpoints/openapi/chat/completions`, model `google/<id>`).
- The same key check, quota, Model Armor prompt/response checks and usage headers apply to both
  APIs; one variable (`llm.api`) selects extraction and backend URL.
- The gateway **overwrites the request's `model`** with the API product's model.
- `/generate` stays, so existing callers don't break.
- Streaming is refused (400) while the response guardrail needs the complete answer.

## Consequences
- Zero gateway-specific code in agents; framework choice stays free.
- Multi-provider later (e.g. Gemma on GKE, Phase 5c) is a gateway routing change, not an agent change.
- The proxy now carries two request formats: more extraction code to maintain (two JS paths).
- **A blocked response is a 400** (proxy revision 5). It was a 502 at first, and OpenAI-style clients
  retry 5xx: in 5a one blocked question took the agent 43 s, consistent with retries, each generating (and billing) the answer
  again. A guardrail block is not transient, so a retry can only fail again; 4xx are not retried
  (except 408/409/429). After the change the logs show a single call (no retries). Alternative not taken:
  `200` + `finish_reason: "content_filter"` (OpenAI's convention for filtered output): it hides the
  block inside a "success", so an agent that doesn't check `finish_reason` treats it as an answer.
- **Error bodies move to OpenAI's shape**, `{"error":{"type","code","message",...}}`, so client
  libraries surface the message (LiteLLM: `BadRequestError ... Response withheld by platform
  guardrail`). `RF-ResponseBlocked` was first (revision 5); since **proxy revision 6** (2026-12-15)
  every RaiseFault uses it: `prompt_blocked`, `streaming_not_supported`, `not_found` (type
  `invalid_request_error`) and `guardrail_unavailable` (type `server_error`, still a **503**: Model
  Armor being down IS transient, so a client retry is welcome and the gateway still fails closed).
  Why it matters, measured in 5b: with the flat shape a blocked prompt reached the Agent Runtime
  caller as only `Error code: 400`; with the nested shape it arrives as `Prompt blocked by platform
  guardrail`. LiteLLM reads `error.message`; a flat `error` string has none.
  Still open: Apigee's built-in faults (bad key, quota) answer `{"fault":...}`; aligning them needs a
  FaultRule (Phase 8).

## Alternatives considered
- **Custom ADK model adapter per agent** (subclass `BaseLlm`): no gateway change, but knowledge of the
  gateway spreads into every agent, breaks with ADK upgrades, and needs streaming written by hand.
- **Shared internal client library**: common in large enterprises; still a library every team must
  upgrade, and tied to one language.
- **Gemini-native pass-through** (the gateway mimics `…/models/{model}:generateContent`, agents set the
  SDK's base URL): transparent for Gemini SDKs, but Gemini-only; weaker multi-provider story.
