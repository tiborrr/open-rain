#!/usr/bin/env bash
# Builds the Blood OPERA radar worker for linux/amd64 on the MacBook and deploys
# it to OMARCHY (~/deployments/open-rain), serving static PNGs at
# https://open-rain.casteleijn.com/radar/uk/.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

host="${OPEN_RAIN_HOST:-OMARCHY}"
site="https://open-rain.casteleijn.com"
image="open-rain-radar:latest"

echo "==> Building $image (linux/amd64) locally..."
docker build --platform linux/amd64 -t "$image" radar-worker/

echo "==> Streaming $image to $host..."
docker save "$image" | gzip -1 | ssh -o BatchMode=yes "$host" 'gunzip | docker load'

echo "==> Updating ~/deployments/open-rain on $host..."
ssh -o BatchMode=yes "$host" 'mkdir -p ~/deployments/open-rain/radar/uk'
rsync -a --inplace website/nginx.conf "$host:deployments/open-rain/"
rsync -a --inplace website/docker-compose.yml "$host:deployments/open-rain/"

ssh -o BatchMode=yes "$host" '
  set -euo pipefail
  cd ~/deployments/open-rain
  docker compose config -q
  docker compose up -d
  docker exec open-rain-web nginx -t
  docker exec open-rain-web nginx -s reload
'

echo "==> Waiting for initial frames.json..."
for i in $(seq 1 20); do
  if curl -fsS "$site/radar/uk/frames.json" -o /tmp/open-rain-frames.json 2>/dev/null; then
    break
  fi
  sleep 2
done

echo "==> Live frames.json headers:"
curl -fsSI "$site/radar/uk/frames.json" | grep -iE '^(http/|cache-control|access-control-allow-origin|content-type)'
first_png=$(python3 -c 'import json; d=json.load(open("/tmp/open-rain-frames.json")); print(d["frames"][-1]["file"])')
echo "==> Live PNG ($first_png) headers:"
curl -fsSI "$site/radar/uk/$first_png" | grep -iE '^(http/|cache-control|access-control-allow-origin|content-type|content-length)'
echo "==> Container memory footprint on $host:"
ssh -o BatchMode=yes "$host" 'docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}" open-rain-radar open-rain-web'
