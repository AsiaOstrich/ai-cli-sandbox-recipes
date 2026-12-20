# Test image. Versions are pinned by default; the "latest" CI job overrides them.
FROM node:22-trixie-slim
ARG CODEX_VERSION=0.179.0
ARG SRT_VERSION=0.0.84
ARG CLAUDE_CODE_VERSION=2.1.353
RUN apt-get update \
 && apt-get install -y --no-install-recommends bubblewrap socat ripgrep curl ca-certificates python3 git jq \
 && rm -rf /var/lib/apt/lists/*
RUN npm install -g "@openai/codex@${CODEX_VERSION}" "@anthropic-ai/sandbox-runtime@${SRT_VERSION}" "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" \
 && npm cache clean --force
# Unprivileged user: the sandbox must work without root.
RUN useradd -m -s /bin/bash dev && mkdir -p /cases && chown dev:dev /cases
USER dev
WORKDIR /home/dev
