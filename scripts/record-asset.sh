#!/usr/bin/env bash
# scripts/record-asset.sh — Append or replace a release artifact in dist manifests:
#   SHA256SUMS, BLAKE2BSUMS, FINGERPRINT, and checksums.json.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/record-asset.sh --dir <dist-dir> --file <artifact-path>

Options:
  --dir <dist-dir>       Directory containing SHA256SUMS, BLAKE2BSUMS, FINGERPRINT, checksums.json
  --file <artifact>      Artifact to record (basename is used as the manifest name)
  -h, --help             Show this help message
EOF_USAGE
}

_die() {
  printf '[record-asset][ERROR] %s\n' "$1" >&2
  exit 1
}

DIST_DIR=""
ASSET_PATH=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dir)
      [ "$#" -ge 2 ] || _die "Missing value for --dir"
      DIST_DIR="$2"
      shift 2
      ;;
    --file)
      [ "$#" -ge 2 ] || _die "Missing value for --file"
      ASSET_PATH="$2"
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

[ -n "$DIST_DIR" ] || _die "Missing --dir"
[ -n "$ASSET_PATH" ] || _die "Missing --file"
[ -d "$DIST_DIR" ] || _die "Manifest directory not found: ${DIST_DIR}"
[ -f "$ASSET_PATH" ] || _die "Artifact not found: ${ASSET_PATH}"

ASSET_NAME="$(basename "$ASSET_PATH")"
case "$ASSET_NAME" in
  ""|*[!A-Za-z0-9._-]*)
    _die "Refusing unsafe artifact name: ${ASSET_NAME}"
    ;;
esac

[ -f "${DIST_DIR}/SHA256SUMS" ] || _die "Missing ${DIST_DIR}/SHA256SUMS"
[ -f "${DIST_DIR}/BLAKE2BSUMS" ] || _die "Missing ${DIST_DIR}/BLAKE2BSUMS"
[ -f "${DIST_DIR}/FINGERPRINT" ] || _die "Missing ${DIST_DIR}/FINGERPRINT"
[ -f "${DIST_DIR}/checksums.json" ] || _die "Missing ${DIST_DIR}/checksums.json"

_sha256_file() {
  local target="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$target" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$target" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  else
    _die "No SHA-256 tool found (expected sha256sum or shasum)."
  fi
}

_resolve_b2sum() {
  local cand
  for cand in \
    "$(command -v b2sum 2>/dev/null || true)" \
    "$(command -v gb2sum 2>/dev/null || true)" \
    "/opt/homebrew/opt/coreutils/libexec/gnubin/b2sum" \
    "/usr/local/opt/coreutils/libexec/gnubin/b2sum"
  do
    if [ -n "$cand" ] && [ -x "$cand" ]; then
      printf '%s' "$cand"
      return 0
    fi
  done
  return 1
}

_short_fingerprint() {
  local digest="$1"
  printf '%s %s %s %s' \
    "${digest:0:4}" \
    "${digest:4:4}" \
    "${digest:8:4}" \
    "${digest:12:4}"
}

_rewrite_sums_line() {
  local sums_file="$1"
  local digest="$2"
  local name="$3"
  local tmp
  tmp="$(umask 077; mktemp "${DIST_DIR}/.tmp.XXXXXX")" || _die "mktemp failed"
  awk -v n="$name" '$2 != n { print }' "$sums_file" > "$tmp"
  printf '%s  %s\n' "$digest" "$name" >> "$tmp"
  mv -f "$tmp" "$sums_file"
}

B2SUM_BIN="$(_resolve_b2sum || true)"
[ -n "$B2SUM_BIN" ] || _die "b2sum is required to update BLAKE2BSUMS (on macOS: brew install coreutils)."

ASSET_SHA="$(_sha256_file "$ASSET_PATH")"
ASSET_B2="$("$B2SUM_BIN" -l 256 "$ASSET_PATH" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')"
ASSET_FP="$(_short_fingerprint "$ASSET_SHA")"
ASSET_BYTES="$(wc -c < "$ASSET_PATH" | tr -d '[:space:]')"

_rewrite_sums_line "${DIST_DIR}/SHA256SUMS" "$ASSET_SHA" "$ASSET_NAME"
_rewrite_sums_line "${DIST_DIR}/BLAKE2BSUMS" "$ASSET_B2" "$ASSET_NAME"

FP_TMP="$(umask 077; mktemp "${DIST_DIR}/.tmp.XXXXXX")" || _die "mktemp failed"
awk -v n="$ASSET_NAME" '
  $1 == n { next }
  { print }
' "${DIST_DIR}/FINGERPRINT" > "$FP_TMP"
printf '%s  %s  %s\n' "$ASSET_NAME" "$ASSET_FP" "$ASSET_SHA" >> "$FP_TMP"
mv -f "$FP_TMP" "${DIST_DIR}/FINGERPRINT"

if command -v jq >/dev/null 2>&1; then
  JSON_TMP="$(umask 077; mktemp "${DIST_DIR}/.tmp.XXXXXX")" || _die "mktemp failed"
  jq --arg name "$ASSET_NAME" \
     --arg b2 "$ASSET_B2" \
     --arg sha "$ASSET_SHA" \
     --arg fp "$ASSET_FP" \
     --argjson bytes "$ASSET_BYTES" \
     '.assets[$name] = {blake2b_256: $b2, sha256: $sha, fingerprint: $fp, size_bytes: $bytes}' \
     "${DIST_DIR}/checksums.json" > "$JSON_TMP" || {
       rm -f "$JSON_TMP"
       _die "Failed to update checksums.json"
     }
  mv -f "$JSON_TMP" "${DIST_DIR}/checksums.json"
else
  _die "jq is required to update checksums.json"
fi

printf '[record-asset][OK] Recorded %s\n' "$ASSET_NAME"
printf '  SHA-256     : %s\n' "$ASSET_SHA"
printf '  fingerprint : %s\n' "$ASSET_FP"
printf '  BLAKE2b-256 : %s (%s bytes)\n' "$ASSET_B2" "$ASSET_BYTES"
