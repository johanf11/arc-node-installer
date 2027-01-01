#!/usr/bin/env bash
# scripts/next-release-tag.sh — Print the next stable installer tag.
# Reads existing vMAJOR.MINOR.PATCH tags and increments PATCH.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/next-release-tag.sh [--from <tag>]

Options:
  --from <tag>   Compute the successor of this tag instead of the latest stable tag
  -h, --help     Show this help message
EOF_USAGE
}

_die() {
  printf '[next-release-tag][ERROR] %s\n' "$1" >&2
  exit 1
}

FROM_TAG=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --from)
      [ "$#" -ge 2 ] || _die "Missing value for --from"
      FROM_TAG="$2"
      shift 2
      ;;
    -h|--help)
      _usage
      exit 0
      ;;
    *)
      _die "Unknown option: $1"
      ;;
  esac
done

_is_stable_tag() {
  printf '%s' "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'
}

if [ -z "$FROM_TAG" ]; then
  FROM_TAG="$(git tag -l 'v*' | awk '
    $0 ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ {
      split(substr($0, 2), p, ".")
      printf "%d %d %d %s\n", p[1], p[2], p[3], $0
    }
  ' | sort -n -k1,1 -k2,2 -k3,3 | awk 'END { print $4 }')"
fi

[ -n "$FROM_TAG" ] || _die "No stable vMAJOR.MINOR.PATCH tag found."
_is_stable_tag "$FROM_TAG" || _die "Tag '${FROM_TAG}' is not a stable vMAJOR.MINOR.PATCH tag."

MAJOR="${FROM_TAG#v}"
MAJOR="${MAJOR%%.*}"
REST="${FROM_TAG#v${MAJOR}.}"
MINOR="${REST%%.*}"
PATCH="${REST#${MINOR}.}"

NEXT_PATCH=$((PATCH + 1))
printf 'v%s.%s.%s\n' "$MAJOR" "$MINOR" "$NEXT_PATCH"
