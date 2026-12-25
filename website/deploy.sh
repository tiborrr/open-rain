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

for path in / /en/ /de/ /fr/ /privacy/ /en/privacy/ /sitemap.xml /robots.txt /llms.txt /en/index.md; do
  curl -fsS -o /dev/null -w "%{http_code} $path\n" --retry 3 --retry-delay 2 --retry-all-errors "$site$path"
done

# Tell Bing, and the search engines that use its index, what changed today
# (IndexNow). The key is no secret: the site serves it as proof of ownership.
key=e1e8e4d9ed859e9637474dd66f1b0ba4
python3 - "$site" "$key" <<'EOF' | curl -sS -o /dev/null -w "%{http_code} IndexNow\n" --max-time 20 \
  -H 'Content-Type: application/json; charset=utf-8' --data-binary @- https://api.indexnow.org/indexnow || echo "IndexNow failed; the website is live."
import datetime, json, re, sys
site, key = sys.argv[1:]
pages = re.findall(r"<loc>(.*?)</loc><lastmod>(.*?)</lastmod>", open("build/website/sitemap.xml").read())
today = datetime.date.today().isoformat()
urls = [url for url, changed in pages if changed == today]
print(json.dumps({"host": site.removeprefix("https://"), "key": key, "keyLocation": f"{site}/{key}.txt",
                  "urlList": urls or [site + "/"]}))
EOF
