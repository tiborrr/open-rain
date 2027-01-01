#!/usr/bin/env bash
# Builds the web version the way we ship it, to build/web.
#
#   tool/build_web.sh [base href]    /open-rain/ on GitHub Pages; default /
#
# --wasm                  WebAssembly, with JavaScript for older browsers
#                         (web/flutter_bootstrap.js chooses)
# --web-content-hash      new file names for new contents, so that a browser never
#                         mixes the files of two versions
# --no-web-resources-cdn  Flutter's own files from our server, not from Google:
#                         the privacy policy names who gets a request. Only a
#                         script that Roboto lacks still loads a font from Google
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tool/flutter build web --release --base-href "${1:-/}" \
  --wasm --web-content-hash --no-web-resources-cdn
