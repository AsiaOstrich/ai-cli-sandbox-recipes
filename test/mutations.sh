#!/bin/bash
# Remove one protection at a time; the matching check must turn red (FAIL, not INVALID).
# Exit 0 only if every mutation was caught.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TAG=${IMAGE_TAG:-pinned}
IMAGE=ai-cli-sandbox-recipes-test:$TAG
if [ "${SKIP_BUILD:-}" != 1 ]; then
  docker build -q -t "$IMAGE" -f "$ROOT/test/Dockerfile" "$ROOT/test" >/dev/null || { echo "image build failed" >&2; exit 2; }
fi
docker run --rm --privileged -v "$ROOT":/repo:ro "$IMAGE" bash /repo/test/in-container/mutate.sh
rc1=$?
echo
echo "-- mutation: settings.json sets sandbox.enabled=false; the doctor check must turn FAIL --"
out=$(docker run --rm -v "$ROOT":/repo:ro "$IMAGE" bash /repo/test/in-container/doctor.sh --mutate)
echo "$out"
if echo "$out" | grep -q ' FAIL '; then echo "doctor_reads_settings   KILLED"; rc2=0; else echo "doctor_reads_settings   SURVIVED"; rc2=1; fi
[ "$rc1" = 0 ] && [ "$rc2" = 0 ]
