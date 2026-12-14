# SERVICE : Container image for the agent (built by Cloud Build, stored in Artifact Registry)
# LAYER   : Deployment
FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PORT=8080 \
    LITELLM_LOCAL_MODEL_COST_MAP=True
# ^ LiteLLM otherwise downloads its model price list from GitHub at startup. Our egress lockdown
#   blocks that, so every cold start would wait for a timeout. Use the copy inside the package.

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY main.py ./
COPY sales_analyst/ ./sales_analyst/

# Don't run as root inside the container.
RUN useradd --system --no-create-home agent
USER agent

CMD exec uvicorn main:app --host 0.0.0.0 --port ${PORT}
