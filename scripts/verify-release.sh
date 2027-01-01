#!/usr/bin/env bash
# scripts/verify-release.sh — Confirm a tagged installer release is downloadable,
# checksummed, mirrored to the official repo, and reflected on arcxbt.com docs.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/verify-release.sh [--tag <vX.Y.Z>]

Options:
  --tag <vX.Y.Z>   Release tag to verify (default: latest stable tag)
  -h, --help       Show this help message
EOF_USAGE
}

_die() {
  printf '[verify-release][ERROR] %s\n' "$1" >&2
  exit 1
}

_ok() {
  printf '[verify-release][OK] %s\n' "$1"
}

TAG_NAME=""
DEV_REPO="johanf11/arc-node-installer"
OFFICIAL_REPO="buildquietly11/arc-node-installer"
DOCS_URL="https://www.arcxbt.com/docs/node-installer"
HOME_URL="https://www.arcxbt.com/"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --tag)
      [ "$#" -ge 2 ] || _die "Missing value for --tag"
      TAG_NAME="$2"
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

if [ -z "$TAG_NAME" ]; then
  TAG_NAME="$(git tag -l 'v*' | awk '
    $0 ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ {
      split(substr($0, 2), p, ".")
      printf "%d %d %d %s\n", p[1], p[2], p[3], $0
    }
  ' | sort -n -k1,1 -k2,2 -k3,3 | awk 'END { print $4 }')"
fi

[[ "$TAG_NAME" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] \
  || _die "Tag '${TAG_NAME}' is not a stable vMAJOR.MINOR.PATCH tag."

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-verify-release.XXXXXX")"
trap 'rm -rf "$WORKDIR"' EXIT

_download() {
  url="$1"
  dest="$2"
  curl -fsSL --retry 5 --retry-delay 3 --max-time 60 -o "$dest" "$url" \
    || _die "Download failed: ${url}"
}

_require_asset() {
  repo="$1"
  asset="$2"
  url="https://github.com/${repo}/releases/download/${TAG_NAME}/${asset}"
  dest="${WORKDIR}/${repo##*/}-${asset}"
  _download "$url" "$dest"
  [ -s "$dest" ] || _die "Empty asset ${asset} from ${repo}"
  _ok "${repo} ${TAG_NAME} ${asset}"
}

_verify_repo() {
  repo="$1"
  prefix="${WORKDIR}/${repo##*/}"
  _require_asset "$repo" "install.sh"
  _require_asset "$repo" "arc-node"
  _require_asset "$repo" "ArcNodeInstaller.dmg"
  _require_asset "$repo" "SHA256SUMS"
  _require_asset "$repo" "BLAKE2BSUMS"
  _require_asset "$repo" "FINGERPRINT"
  _require_asset "$repo" "checksums.json"

  verify_dir="${prefix}-verify"
  mkdir -p "$verify_dir"
  for asset in install.sh arc-node ArcNodeInstaller.dmg SHA256SUMS BLAKE2BSUMS FINGERPRINT checksums.json; do
    cp "${WORKDIR}/${repo##*/}-${asset}" "${verify_dir}/${asset}"
  done
  (
    cd "$verify_dir"
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum -c SHA256SUMS
    else
      shasum -a 256 -c SHA256SUMS
    fi
    grep -F "ArcNodeInstaller.dmg" SHA256SUMS >/dev/null \
      || _die "${repo} SHA256SUMS is missing ArcNodeInstaller.dmg"
    grep -F "ArcNodeInstaller.dmg" FINGERPRINT >/dev/null \
      || _die "${repo} FINGERPRINT is missing ArcNodeInstaller.dmg"
    grep -F "install.sh" FINGERPRINT >/dev/null \
      || _die "${repo} FINGERPRINT is missing install.sh"
  )
  _ok "${repo} checksums and fingerprint cover the DMG"
}

_verify_latest_redirect() {
  repo="$1"
  latest="https://github.com/${repo}/releases/latest/download/ArcNodeInstaller.dmg"
  tagged="https://github.com/${repo}/releases/download/${TAG_NAME}/ArcNodeInstaller.dmg"
  latest_final="$(curl -fsSL -o /dev/null -w '%{url_effective}' "$latest")" \
    || _die "Latest DMG URL failed for ${repo}"
  tagged_final="$(curl -fsSL -o /dev/null -w '%{url_effective}' "$tagged")" \
    || _die "Tagged DMG URL failed for ${repo}"
  [ -n "$latest_final" ] && [ -n "$tagged_final" ] \
    || _die "Could not resolve DMG download URLs for ${repo}"
  _ok "${repo} latest DMG download resolves"
}

_verify_release_notes() {
  repo="$1"
  owner="${repo%%/*}"
  notes_json="${WORKDIR}/${owner}-release.json"
  notes_body="${WORKDIR}/${owner}-notes.md"
  command -v jq >/dev/null 2>&1 || _die "jq is required to inspect release notes for ${repo}"
  _download "https://api.github.com/repos/${repo}/releases/tags/${TAG_NAME}" "$notes_json"
  jq -r '.body // ""' "$notes_json" > "$notes_body"
  grep -F "https://github.com/${OFFICIAL_REPO}/releases/download/${TAG_NAME}/ArcNodeInstaller.dmg" "$notes_body" >/dev/null \
    || _die "${repo} release notes are missing official ${OFFICIAL_REPO} DMG link"
  grep -F "https://github.com/${OFFICIAL_REPO}/releases/latest/download/ArcNodeInstaller.dmg" "$notes_body" >/dev/null \
    || _die "${repo} release notes are missing official ${OFFICIAL_REPO} latest DMG link"
  if grep -Fi "johanf11" "$notes_body" >/dev/null; then
    _die "${repo} release notes must not reference johanf11"
  fi
  _ok "${repo} release notes point at ${OFFICIAL_REPO}"
}

_page_bundle() {
  page_url="$1"
  html="${WORKDIR}/page.html"
  curl -fsSL --max-time 30 -o "$html" "$page_url" || _die "Could not fetch ${page_url}"
  js_path="$(awk 'match($0, /\/assets\/index-[^"]+\.js/) { print substr($0, RSTART, RLENGTH); exit }' "$html")"
  [ -n "$js_path" ] || _die "Could not find the ArcXBT JS bundle on ${page_url}"
  curl -fsSL --max-time 30 -o "${WORKDIR}/bundle.js" "https://www.arcxbt.com${js_path}" \
    || _die "Could not fetch the ArcXBT JS bundle"
}

_require_bundle_text() {
  needle="$1"
  grep -F "$needle" "${WORKDIR}/bundle.js" >/dev/null \
    || _die "Docs/site bundle is missing: ${needle}"
}

_verify_repo "$DEV_REPO"
_verify_repo "$OFFICIAL_REPO"
_verify_latest_redirect "$DEV_REPO"
_verify_latest_redirect "$OFFICIAL_REPO"
_verify_release_notes "$DEV_REPO"
_verify_release_notes "$OFFICIAL_REPO"

_page_bundle "$HOME_URL"
_require_bundle_text "https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg"
_ok "Homepage Download Installer points at the official latest DMG"

_page_bundle "$DOCS_URL"
_require_bundle_text "https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg"
_require_bundle_text "https://github.com/buildquietly11/arc-node-installer/releases/latest/download/SHA256SUMS"
_require_bundle_text "https://github.com/buildquietly11/arc-node-installer/releases/latest/download/FINGERPRINT"
_require_bundle_text "https://github.com/buildquietly11/arc-node-installer"
_require_bundle_text "Confirm the hash fingerprint"
_ok "Docs download section points at the official latest DMG, checksums, and fingerprint"

_ok "Release ${TAG_NAME} is published, mirrored, downloadable, and documented"
