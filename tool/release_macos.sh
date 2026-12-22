#!/usr/bin/env bash
# Builds the macOS app of a released version on this Mac and attaches the zip
# to its GitHub release. macOS and iOS are never built on GitHub runners; run
# this on the owner's MacBook after release.yml has created the release.
#
#   tool/release_macos.sh              the latest GitHub release
#   tool/release_macos.sh 1.12.0       a given version
#   tool/release_macos.sh --dry-run    build the zip, do not upload it
#
# It builds the tagged commit in a temporary worktree, so your checkout and
# its uncommitted changes are left alone.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

upload=true
version=
for arg in "$@"; do
  case "$arg" in
    --dry-run) upload=false ;;
    -*) echo "Unknown option: $arg" >&2; exit 2 ;;
    *) version=$arg ;;
  esac
done

[ "$(uname)" = Darwin ] || { echo "Run this on the MacBook (macOS)." >&2; exit 1; }

if [ -z "$version" ]; then
  version=$(gh release view --json tagName -q .tagName)
fi
gh release view "$version" >/dev/null || { echo "No GitHub release $version" >&2; exit 1; }
git fetch -q origin "refs/tags/$version:refs/tags/$version"

repo=$PWD
dist="$repo/build/release"
zip="$dist/open-rain-$version-macos.zip"
tree=$(mktemp -d "${TMPDIR:-/tmp}/open-rain-macos.XXXXXX")
cleanup() { git -C "$repo" worktree remove --force "$tree" 2>/dev/null || rm -rf "$tree"; }
trap cleanup EXIT

git worktree add -q --detach "$tree" "$version"
(
  cd "$tree"
  "$repo/tool/flutter" pub get --enforce-lockfile >/dev/null
  "$repo/tool/flutter" build macos --release
)

mkdir -p "$dist"
rm -f "$zip"
ditto -c -k --keepParent "$tree/build/macos/Build/Products/Release/flutter_weather.app" "$zip"
echo "Built $zip"

if $upload; then
  gh release upload "$version" "$zip" --clobber
  echo "Attached to https://github.com/$(gh repo view --json nameWithOwner -q .nameWithOwner)/releases/tag/$version"
fi
