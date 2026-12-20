#!/bin/bash
# Build the pinned test image and run every check. Exit 0 only if every check is PASS.
# Env: CODEX_VERSION, SRT_VERSION, CLAUDE_CODE_VERSION (default: pinned in test/Dockerfile),
#      IMAGE_TAG (default "pinned"), SKIP_BUILD=1 to reuse an existing image.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TAG=${IMAGE_TAG:-pinned}
IMAGE=ai-cli-sandbox-recipes-test:$TAG
if [ "${SKIP_BUILD:-}" != 1 ]; then
  # ${args[@]+...}: bash 3.2 (macOS /bin/bash) treats an empty array as unbound under `set -u`.
  args=()
  [ -n "${CODEX_VERSION:-}" ] && args+=(--build-arg "CODEX_VERSION=$CODEX_VERSION")
  [ -n "${SRT_VERSION:-}" ] && args+=(--build-arg "SRT_VERSION=$SRT_VERSION")
  [ -n "${CLAUDE_CODE_VERSION:-}" ] && args+=(--build-arg "CLAUDE_CODE_VERSION=$CLAUDE_CODE_VERSION")
  docker build -q -t "$IMAGE" ${args[@]+"${args[@]}"} -f "$ROOT/test/Dockerfile" "$ROOT/test" >/dev/null || { echo "image build failed" >&2; exit 2; }
fi
# --privileged: bubblewrap needs to create user namespaces inside the container. Test only.
docker run --rm --privileged -v "$ROOT":/repo:ro "$IMAGE" bash -c '
  echo "versions: $(codex --version) | srt $(srt --version) | $(claude --version) | $(bwrap --version) | $(uname -m)"
  bash /repo/test/in-container/suite.sh'
rc1=$?
# Second container, NOT privileged: bubblewrap cannot start there, which makes `claude doctor`'s
# sandbox line a usable signal that Claude Code read settings.json.
echo
echo "-- Claude Code reads settings.json (model-free, unprivileged container) --"
docker run --rm -v "$ROOT":/repo:ro "$IMAGE" bash /repo/test/in-container/doctor.sh
rc2=$?
[ "$rc1" = 0 ] && [ "$rc2" = 0 ]
