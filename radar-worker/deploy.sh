#!/usr/bin/env bash
# Builds the Blood OPERA radar worker for linux/amd64 on the MacBook and deploys
# it to OMARCHY (~/deployments/open-rain/docker-compose.radar.yml), without
# overwriting open-rain-web's docker-compose.yml (whose patched nginx tag is
# maintained on the server).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

host="${OPEN_RAIN_HOST:-OMARCHY}"
site="https://open-rain.casteleijn.com"
image="open-rain-radar:latest"
deploy_started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo "==> Building $image (linux/amd64) locally..."
docker build --platform linux/amd64 -t "$image" radar-worker/

echo "==> Streaming $image to $host..."
docker save "$image" | gzip -1 | ssh -o BatchMode=yes "$host" 'gunzip | docker load'

echo "==> Updating ~/deployments/open-rain on $host..."
ssh -o BatchMode=yes "$host" 'mkdir -p ~/deployments/open-rain/radar/uk'
# Never overwrite docker-compose.yml (patched nginx image lives on the server).
rsync -a --ignore-existing website/docker-compose.yml "$host:deployments/open-rain/"
rsync -a --inplace website/nginx.conf "$host:deployments/open-rain/"
rsync -a --inplace radar-worker/docker-compose.radar.yml "$host:deployments/open-rain/"

ssh -o BatchMode=yes "$host" '
  set -euo pipefail
  cd ~/deployments/open-rain
  docker compose -f docker-compose.radar.yml config -q
  docker compose -f docker-compose.radar.yml up -d --force-recreate
  docker exec open-rain-web nginx -t
  docker exec open-rain-web nginx -s reload
'

echo "==> Waiting for fresh frames.json (generated >= $deploy_started)..."
fresh=0
for _ in $(seq 1 25); do
  if curl -fsS "$site/radar/uk/frames.json" -o /tmp/open-rain-frames.json 2>/dev/null; then
    gen="$(python3 -c 'import json; print(json.load(open("/tmp/open-rain-frames.json")).get("generated", ""))' 2>/dev/null || true)"
    if [ -n "$gen" ] && [[ "$gen" > "$deploy_started" || "$gen" == "$deploy_started" ]]; then
      fresh=1
      break
    fi
  fi
  sleep 2
done
if [ "$fresh" -ne 1 ]; then
  echo "ERROR: frames.json was not refreshed after $deploy_started" >&2
  exit 1
fi

echo "==> Live frames.json headers:"
curl -fsSI "$site/radar/uk/frames.json" | grep -iE '^(http/|cache-control|access-control-allow-origin|content-type)'
first_png=$(python3 -c 'import json; d=json.load(open("/tmp/open-rain-frames.json")); print(d["frames"][-1]["file"])')
echo "==> Live PNG ($first_png) headers:"
curl -fsSI "$site/radar/uk/$first_png" | grep -iE '^(http/|cache-control|access-control-allow-origin|content-type|content-length)'
echo "==> Container memory footprint on $host:"
ssh -o BatchMode=yes "$host" 'docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}" open-rain-radar open-rain-web'
