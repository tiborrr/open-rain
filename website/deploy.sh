#!/bin/bash
# Builds the website and puts it live on https://open-rain.casteleijn.com
# (OMARCHY, ~/deployments/open-rain, behind global-gateway and Cloudflare).
set -euo pipefail
cd "$(dirname "$0")/.."
host="${OPEN_RAIN_HOST:-OMARCHY}"
site=https://open-rain.casteleijn.com

python3 website/build.py
ssh -o BatchMode=yes "$host" 'mkdir -p ~/deployments/open-rain/public'
# docker-compose.yml only the first time: its image tag is kept up to date on
# the server, with the security patches of the other nginx containers.
rsync -a --ignore-existing website/docker-compose.yml "$host:deployments/open-rain/"
# In place: the container has this file mounted.
rsync -a --inplace website/nginx.conf "$host:deployments/open-rain/"
rsync -a --delete --delay-updates build/website/ "$host:deployments/open-rain/public/"
ssh -o BatchMode=yes "$host" 'cd ~/deployments/open-rain && docker compose up -d && docker exec open-rain-web nginx -t && docker exec open-rain-web nginx -s reload'

for path in / /en/ /de/ /fr/ /privacy/ /sitemap.xml /robots.txt; do
  curl -fsS -o /dev/null -w "%{http_code} $path\n" --retry 3 --retry-delay 2 --retry-all-errors "$site$path"
done
