"""
SERVICE : Agent Runtime (Gemini Enterprise Agent Platform, formerly Agent Engine) — entrypoint
LAYER   : Agent runtime glue (5b; Cloud Run and GKE use main.py instead)
WHY     : Agent Runtime doesn't run our web server. It imports THIS module inside Google's project
          and serves the object `app` through its own API (:query / :streamQuery).
          AdkApp wraps the same root_agent as on Cloud Run and adds what main.py had to fake:
            - sessions: MANAGED by Agent Runtime (persisted, shared by all instances), instead of
              in memory (5a: lost on restart, hence max-instances 1)
          It is imported REMOTELY, where the agent's environment variables exist (gateway URL,
          and the key from Secret Manager). That's why the deploy uses SOURCE FILES and not a
          pickled object: pickling locally would freeze the gateway key into the uploaded file.
"""
try:  # the SDK's module name is changing with the Agent Platform rename; accept both
    from agentplatform.agent_engines import AdkApp  # type: ignore
except ImportError:
    from vertexai.agent_engines import AdkApp

from .agent import root_agent

app = AdkApp(agent=root_agent)
