FROM public.ecr.aws/docker/library/python:3.12-slim-trixie

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# ── System tools required by the shell demos (git/htop/vim/jq/curl/ripgrep…) ──
# Install BEFORE pip steps so the apt layer is cached and re-used across rebuilds.
RUN apt-get update && apt-get install -y --no-install-recommends \
        git curl ca-certificates unzip jq ripgrep htop vim less procps coreutils \
        build-essential \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# ── Node.js 20 (used by demos and as a Kiro / coding-agent dependency) ───────
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - && \
    apt-get install -y --no-install-recommends nodejs && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir uv

ARG UV_DEFAULT_INDEX
ARG UV_INDEX

WORKDIR /app

ENV UV_SYSTEM_PYTHON=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_NO_PROGRESS=1 \
    PYTHONUNBUFFERED=1 \
    DOCKER_CONTAINER=1 \
    UV_DEFAULT_INDEX=${UV_DEFAULT_INDEX} \
    UV_INDEX=${UV_INDEX} \
    PATH="/app/.venv/bin:$PATH"

RUN useradd -m -u 1000 bedrock_agentcore && \
    mkdir -p /workspace && chown bedrock_agentcore:bedrock_agentcore /workspace

# ── Pre-install Kiro CLI so demo 6 doesn't have to download ~500MB at runtime ─
# The official installer drops three binaries into $HOME/.local/bin:
#   kiro-cli, kiro-cli-chat, kiro-cli-term
# We install into /home/bedrock_agentcore/.local/bin and bake that into PATH
# so every shell session can just type `kiro-cli login` without further setup.
USER bedrock_agentcore
RUN curl -fsSL https://cli.kiro.dev/install -o /tmp/kiro-install.sh && \
    bash /tmp/kiro-install.sh --force && \
    rm /tmp/kiro-install.sh && \
    /home/bedrock_agentcore/.local/bin/kiro-cli --version
USER root

ENV PATH="/home/bedrock_agentcore/.local/bin:${PATH}"

COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project

COPY --chown=bedrock_agentcore:bedrock_agentcore . .
RUN uv sync --frozen --no-dev

USER bedrock_agentcore

# Auth model for Bedrock from inside the container:
#   The runtime task role (provisioned by AgentCore CDK) gets bedrock:InvokeModel.
#   boto3 / Kiro / Strands automatically pick it up via the default credentials chain.
#   No API key in the image, no env injection at runtime — pure SigV4.

# AgentCore Runtime service contract ports
# https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/runtime-service-contract.html
EXPOSE 8080 8000 9000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD curl -f http://localhost:8080/health || exit 1

CMD ["opentelemetry-instrument", "python", "-m", "main"]
