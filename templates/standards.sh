#!/usr/bin/env bash
# LOCKED by flutter-standards. Do not edit: preflight compares every byte.
# Runs the tools of the version pinned in .standards-version, from a cached
# checkout, so they also start when this project's own packages do not install.
#   tool/standards.sh help
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

url={{url}}
sha=$(tr -d '[:space:]' <.standards-version)
[[ $sha =~ ^[0-9a-f]{40}$ ]] || { echo ".standards-version must hold a full commit SHA." >&2; exit 2; }

cache=${XDG_CACHE_HOME:-$HOME/.cache}/flutter-standards/$sha
if [ "$(git -C "$cache" rev-parse HEAD 2>/dev/null)" != "$sha" ] ||
  [ -n "$(git -C "$cache" status --porcelain 2>/dev/null)" ]; then
  tmp=$cache.$$
  mkdir -p "$(dirname "$cache")"
  rm -rf "$cache" "$tmp"
  git clone --quiet "$url" "$tmp"
  git -C "$tmp" -c advice.detachedHead=false checkout --quiet "$sha"
  mv "$tmp" "$cache"
fi
exec dart "$cache/packages/preflight/bin/standards.dart" "$@"
