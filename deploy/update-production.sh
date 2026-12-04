#!/usr/bin/env bash
set -euo pipefail

cd /var/www/rayban
repository=https://github.com/alihashemi8/Rayban.git
revision=$(git ls-remote --exit-code "$repository" refs/heads/main | cut -f1)
[[ "$revision" =~ ^[0-9a-f]{40}$ ]]

compose=(docker compose --project-name rayban --env-file "$PWD/.env" -f "$PWD/docker-compose.yml")
container=$("${compose[@]}" ps -q rayban)
if [[ -n "$container" ]] &&
  [[ "$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$container")" == "$revision" ]] &&
  [[ "$(docker inspect --format '{{.State.Health.Status}}' "$container")" == healthy ]]; then
  exit 0
fi

runs=$(curl --fail --silent --show-error --max-time 20 --get \
  --data-urlencode "head_sha=$revision" --data-urlencode branch=main \
  --data-urlencode event=push \
  https://api.github.com/repos/alihashemi8/Rayban/actions/workflows/ci.yml/runs)
if ! python3 -c '
import json
import sys

runs = json.load(sys.stdin)["workflow_runs"]
if not runs:
    sys.exit(1)

run = runs[0]
sys.exit(not (
    run["head_sha"] == sys.argv[1]
    and run["head_branch"] == "main"
    and run["event"] == "push"
    and run["status"] == "completed"
    and run["conclusion"] == "success"
))
' "$revision" <<< "$runs"; then
  exit 0
fi

release=$(mktemp -d)
trap 'rm -rf -- "$release"' EXIT
git fetch --no-tags "$repository" "$revision"
git archive "$revision" | tar -x -C "$release"

candidate="rayban-rayban:$revision"
docker build --build-arg RAYBAN_NODE_IMAGE=public.ecr.aws/docker/library/node:22-alpine \
  --label "org.opencontainers.image.revision=$revision" --tag "$candidate" "$release"

current_head=$(git ls-remote --exit-code "$repository" refs/heads/main | cut -f1)
[[ "$current_head" == "$revision" ]] || exit 0

if [[ -n "$container" ]]; then
  previous_image=$(docker inspect --format '{{.Image}}' "$container")
  docker tag "$previous_image" rayban-rayban:rollback
fi

if ! RAYBAN_IMAGE="$candidate" "${compose[@]}" up -d --no-build --wait --wait-timeout 90; then
  if [[ -n "$container" ]]; then
    RAYBAN_IMAGE=rayban-rayban:rollback "${compose[@]}" up -d --no-build --wait --wait-timeout 90
  fi
  exit 1
fi

active_container=$("${compose[@]}" ps -q rayban)
[[ "$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$active_container")" == "$revision" ]]
printf 'Deployed Rayban revision %s\n' "$revision"
