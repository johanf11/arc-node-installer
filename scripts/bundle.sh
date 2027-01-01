#!/usr/bin/env bash
# scripts/bundle.sh — Deterministically bundle buildquietly11/arc-node-installer into
# standalone release assets:
#   - dist/install.sh      (self-contained single-file installer for curl | bash)
#   - dist/arc-node        (self-contained standalone CLI executable)
#   - dist/BLAKE2BSUMS     (primary BLAKE2b-256 integrity manifest)
#   - dist/SHA256SUMS      (SHA-256 manifest for every release artifact; stock macOS)
#   - dist/FINGERPRINT     (short human-readable Hash Security Fingerprint)
#   - dist/checksums.json  (machine-readable manifest for web UIs & GitHub Releases)
#
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

_arc_bundle_script_dir() {
  CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P
}

SCRIPT_DIR="$(_arc_bundle_script_dir)"
REPO_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd -P)"

OUT_DIR="${REPO_ROOT}/dist"
RELEASE_VERSION="${ARC_RELEASE_VERSION:-}"

# Ordered library list matching install.sh and bin/arc-node dependency order.
LIBS="address.sh hardware.sh checksums.sh config_gen.sh presets.sh service.sh tunnel.sh status_push.sh"

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/bundle.sh [--out <dir>] [--version <semver>]

Options:
  --out <dir>          Output directory for bundled artifacts (default: ./dist)
  --version <semver>   Release version recorded in checksums.json (default: 1.0.0)
  -h, --help           Show this help message
EOF_USAGE
}

_die() {
  printf '[bundle][ERROR] %s\n' "$1" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --out)
      [ "$#" -ge 2 ] || _die "Missing value for --out"
      OUT_DIR="$2"
      shift 2
      ;;
    --version)
      [ "$#" -ge 2 ] || _die "Missing value for --version"
      RELEASE_VERSION="$2"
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

if [ -z "$RELEASE_VERSION" ]; then
  RELEASE_VERSION="1.0.0"
fi

RE_VER='^[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9._-]+)?$'
if ! [[ "$RELEASE_VERSION" =~ $RE_VER ]]; then
  _die "Invalid release version '${RELEASE_VERSION}' (expected semver like 1.0.0 or 1.0.0-rc.1)."
fi

case "$OUT_DIR" in
  ""|*[[:cntrl:]]*)
    _die "Invalid output directory."
    ;;
  /|/etc|/usr|/var|/tmp|/private|/Users|/home|/System|/Library|/Applications|/bin|/sbin|/lib|/opt|/root)
    _die "Refusing unsafe output directory: ${OUT_DIR}"
    ;;
esac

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

B2SUM_BIN="$(_resolve_b2sum || true)"
if [ -z "$B2SUM_BIN" ]; then
  _die "b2sum is required to generate primary BLAKE2BSUMS (on macOS: brew install coreutils)."
fi

_sha256_file() {
  local target="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$target" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$target" | awk '{print $1}'
  else
    _die "No SHA-256 tool found (expected sha256sum or shasum)."
  fi
}

_blake2b256_file() {
  local target="$1"
  "$B2SUM_BIN" -l 256 "$target" | awk '{print $1}'
}

_short_fingerprint() {
  local digest="$1"
  printf '%s %s %s %s' \
    "${digest:0:4}" \
    "${digest:4:4}" \
    "${digest:8:4}" \
    "${digest:12:4}"
}

_assert_no_sentinel() {
  local file="$1"
  local sentinel="$2"
  if grep -Fqx -- "$sentinel" "$file"; then
    _die "Heredoc sentinel '${sentinel}' collides with content in ${file}."
  fi
}

_emit_stripped_lib() {
  local lib_path="$1"
  local lib_name
  lib_name="$(basename "$lib_path")"
  printf '# --- INLINED: lib/%s ---\n' "$lib_name"
  awk 'NR==1 && $0 ~ /^#!\// { next } { print }' "$lib_path"
  printf '# --- END INLINED: lib/%s ---\n\n' "$lib_name"
}

_verify_markers_once() {
  local file="$1"
  local begin_marker="$2"
  local end_marker="$3"
  local b_cnt e_cnt
  b_cnt="$(grep -Fcx -- "$begin_marker" "$file" || true)"
  e_cnt="$(grep -Fcx -- "$end_marker" "$file" || true)"
  [ "$b_cnt" = "1" ] || _die "Expected exactly 1 '${begin_marker}' in ${file} (found ${b_cnt})."
  [ "$e_cnt" = "1" ] || _die "Expected exactly 1 '${end_marker}' in ${file} (found ${e_cnt})."
}

_build_with_replacement() {
  local src_file="$1"
  local begin_marker="$2"
  local end_marker="$3"
  local replacement_file="$4"
  local out_file="$5"

  awk -v bm="$begin_marker" -v em="$end_marker" -v rf="$replacement_file" '
    $0 == bm {
      while ((getline line < rf) > 0) print line
      close(rf)
      skip = 1
      next
    }
    skip && $0 == em {
      skip = 0
      next
    }
    !skip { print }
  ' "$src_file" > "$out_file"
}

# Read pinned upstream versions from lib/checksums.sh without side effects.
KNOTS_VER="$(
  bash -c 'set -euo pipefail; . "$1"; printf "%s" "$ARC_KNOTS_VERSION"' _ "${REPO_ROOT}/lib/checksums.sh"
)"
RATUM_VER="$(
  bash -c 'set -euo pipefail; . "$1"; printf "%s" "$ARC_RATUM_VERSION"' _ "${REPO_ROOT}/lib/checksums.sh"
)"

# Verify required source files exist before creating output.
[ -r "${REPO_ROOT}/install.sh" ] || _die "Missing install.sh"
[ -r "${REPO_ROOT}/bin/arc-node" ] || _die "Missing bin/arc-node"
[ -r "${REPO_ROOT}/config/pools.json" ] || _die "Missing config/pools.json"
for lib_name in $LIBS; do
  [ -r "${REPO_ROOT}/lib/${lib_name}" ] || _die "Missing lib/${lib_name}"
done

_verify_markers_once "${REPO_ROOT}/install.sh" "# --- BEGIN LIB SOURCES ---" "# --- END LIB SOURCES ---"
_verify_markers_once "${REPO_ROOT}/bin/arc-node" "# --- BEGIN ARC_NODE LIB LOADER ---" "# --- END ARC_NODE LIB LOADER ---"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-bundle.XXXXXX")" || _die "mktemp failed"
trap 'rm -rf "$TMP_DIR"' EXIT INT TERM

# 1. Assemble shared inlined libraries block.
INLINED_LIBS="${TMP_DIR}/inlined_libs.sh"
: > "$INLINED_LIBS"
for lib_name in $LIBS; do
  _emit_stripped_lib "${REPO_ROOT}/lib/${lib_name}" >> "$INLINED_LIBS"
done

# 2. Build standalone dist/arc-node.
CLI_REPL="${TMP_DIR}/cli_replacement.sh"
{
  cat "$INLINED_LIBS"
  cat <<'EOF_CLI_LOADER'
_arc_find_lib_dir() {
  printf ''
  return 1
}

_arc_load_libs() {
  return 0
}
EOF_CLI_LOADER
} > "$CLI_REPL"

STAGED_CLI="${TMP_DIR}/arc-node"
_build_with_replacement \
  "${REPO_ROOT}/bin/arc-node" \
  "# --- BEGIN ARC_NODE LIB LOADER ---" \
  "# --- END ARC_NODE LIB LOADER ---" \
  "$CLI_REPL" \
  "$STAGED_CLI"
chmod 0755 "$STAGED_CLI"
bash -n "$STAGED_CLI" || _die "Bundled dist/arc-node failed bash -n syntax check."

# 3. Assemble embedded asset writer helpers for standalone dist/install.sh
#    (plaintext single-quoted heredocs — zero base64, fully human-auditable).
EMBED_HELPERS="${TMP_DIR}/embed_helpers.sh"
POOLS_SENTINEL="__ARC_EMBED_POOLS_JSON_EOF__"
CLI_SENTINEL="__ARC_EMBED_ARC_NODE_EOF__"

_assert_no_sentinel "${REPO_ROOT}/config/pools.json" "$POOLS_SENTINEL"
_assert_no_sentinel "${REPO_ROOT}/bin/arc-node" "$CLI_SENTINEL"

{
  printf '# --- EMBEDDED RELEASE ASSETS (v%s) ---\n' "$RELEASE_VERSION"
  printf 'ARC_BUNDLE_VERSION=%s\n' "'${RELEASE_VERSION}'"
  printf 'export ARC_BUNDLE_VERSION\n\n'

  printf '_arc_write_embedded_pools_json() {\n'
  printf '  local dest_path="${1:-}"\n'
  printf '  local dest_dir tmp_path\n'
  printf '  [ -n "$dest_path" ] || return 1\n'
  printf '  dest_dir="$(dirname "$dest_path")"\n'
  printf '  ( umask 077; mkdir -p "$dest_dir" ) || return 1\n'
  printf '  tmp_path="$( umask 077; mktemp "${dest_dir}/.tmp.XXXXXX" )" || return 1\n'
  printf "  cat <<'%s' > \"\$tmp_path\" || { rm -f \"\$tmp_path\"; return 1; }\n" "$POOLS_SENTINEL"
  cat "${REPO_ROOT}/config/pools.json"
  printf '%s\n' "$POOLS_SENTINEL"
  printf '  chmod 0600 "$tmp_path" || { rm -f "$tmp_path"; return 1; }\n'
  printf '  mv -f "$tmp_path" "$dest_path" || { rm -f "$tmp_path"; return 1; }\n'
  printf '}\n\n'

  printf '_arc_write_embedded_presets() {\n'
  printf '  local dest_dir="${1:-}"\n'
  printf '  local preset_name\n'
  printf '  [ -n "$dest_dir" ] || return 1\n'
  printf '  ( umask 077; mkdir -p "$dest_dir" ) || return 1\n'
  for preset_name in arc-standard core-default knots-filtered max-fees; do
    printf "  cat <<'__ARC_EMBED_PRESET_%s_EOF__' > \"\${dest_dir}/%s.json\" || return 1\n" \
      "$(printf '%s' "$preset_name" | tr '[:lower:]-' '[:upper:]_')" "$preset_name"
    cat "${REPO_ROOT}/config/template-presets/${preset_name}.json"
    printf '__ARC_EMBED_PRESET_%s_EOF__\n' "$(printf '%s' "$preset_name" | tr '[:lower:]-' '[:upper:]_')"
    printf '  chmod 0600 "${dest_dir}/%s.json" || return 1\n' "$preset_name"
  done
  printf '}\n\n'

  printf '_arc_read_embedded_pools_field() {\n'
  printf '  local field="${1:-}"\n'
  printf "  if command -v jq >/dev/null 2>&1; then\n"
  printf '    case "$field" in\n'
  printf "      pool_pubkey)             jq -r '.profiles.arc_primary.pool_pubkey // empty' <<'%s' 2>/dev/null || true\n" "$POOLS_SENTINEL"
  cat "${REPO_ROOT}/config/pools.json"
  printf '%s\n        ;;\n' "$POOLS_SENTINEL"
  printf "      charity_address)         jq -r '.profiles.arc_primary.optional_charity_split.address // empty' <<'%s' 2>/dev/null || true\n" "$POOLS_SENTINEL"
  cat "${REPO_ROOT}/config/pools.json"
  printf '%s\n        ;;\n' "$POOLS_SENTINEL"
  printf "      launch_date|launch_month_days|datum_launch_fee_bps|datum_standard_fee_bps|stratum_launch_fee_bps|stratum_standard_fee_bps)\n"
  printf "        jq -r --arg k \"\$field\" '.profiles.arc_primary[\$k] // empty' <<'%s' 2>/dev/null || true\n" "$POOLS_SENTINEL"
  cat "${REPO_ROOT}/config/pools.json"
  printf '%s\n        ;;\n' "$POOLS_SENTINEL"
  printf '      *) return 1 ;;\n'
  printf '    esac\n'
  printf '    return 0\n'
  printf '  fi\n'
  printf '  case "$field" in\n'
  printf "    pool_pubkey)\n"
  printf "      awk '/\"arc_primary\"/{in_arc=1} in_arc && /\"pool_pubkey\"/{split(\$0,a,\"\\\"\"); print a[4]; exit}' <<'%s'\n" "$POOLS_SENTINEL"
  cat "${REPO_ROOT}/config/pools.json"
  printf '%s\n      ;;\n' "$POOLS_SENTINEL"
  printf "    charity_address)\n"
  printf "      awk '/\"optional_charity_split\"/{in_c=1} in_c && /\"address\"/{split(\$0,a,\"\\\"\"); print a[4]; exit}' <<'%s'\n" "$POOLS_SENTINEL"
  cat "${REPO_ROOT}/config/pools.json"
  printf '%s\n      ;;\n' "$POOLS_SENTINEL"
  printf "    launch_date|launch_month_days|datum_launch_fee_bps|datum_standard_fee_bps|stratum_launch_fee_bps|stratum_standard_fee_bps)\n"
  printf "      awk -v key=\"\$field\" '/\"arc_primary\"/{in_arc=1} in_arc && \$0 ~ \"\\\"\" key \"\\\"\"{line=\$0; sub(/^[^:]*:[[:space:]]*/, \"\", line); gsub(/[\",[:space:]]/, \"\", line); print line; exit}' <<'%s'\n" "$POOLS_SENTINEL"
  cat "${REPO_ROOT}/config/pools.json"
  printf '%s\n      ;;\n' "$POOLS_SENTINEL"
  printf '    *) return 1 ;;\n'
  printf '  esac\n'
  printf '}\n\n'

  printf '_arc_install_embedded_cli() {\n'
  printf '  local target_bin_dir="${1:-}"\n'
  printf '  local target_lib_dir="${2:-}"\n'
  printf '  local target_lib_mode="${3:-0600}"\n'
  printf '  local tmp_file\n'
  printf '  [ -n "$target_bin_dir" ] && [ -n "$target_lib_dir" ] || return 1\n\n'

  printf '  tmp_file="$( umask 077; mktemp "${target_bin_dir}/.tmp.XXXXXX" )" || return 1\n'
  printf "  cat <<'%s' > \"\$tmp_file\" || { rm -f \"\$tmp_file\"; return 1; }\n" "$CLI_SENTINEL"
  cat "${REPO_ROOT}/bin/arc-node"
  printf '%s\n' "$CLI_SENTINEL"
  printf '  chmod 0755 "$tmp_file" || { rm -f "$tmp_file"; return 1; }\n'
  printf '  mv -f "$tmp_file" "${target_bin_dir}/arc-node" || { rm -f "$tmp_file"; return 1; }\n\n'

  for lib_name in $LIBS; do
    upper_key="$(printf '%s' "${lib_name%.sh}" | tr '[:lower:]' '[:upper:]' | tr -c 'A-Z0-9' '_')"
    sentinel="__ARC_EMBED_LIB_${upper_key}_EOF__"
    _assert_no_sentinel "${REPO_ROOT}/lib/${lib_name}" "$sentinel"
    printf '  tmp_file="$( umask 077; mktemp "${target_lib_dir}/.tmp.XXXXXX" )" || return 1\n'
    printf "  cat <<'%s' > \"\$tmp_file\" || { rm -f \"\$tmp_file\"; return 1; }\n" "$sentinel"
    cat "${REPO_ROOT}/lib/${lib_name}"
    printf '%s\n' "$sentinel"
    printf '  chmod "$target_lib_mode" "$tmp_file" || { rm -f "$tmp_file"; return 1; }\n'
    printf '  mv -f "$tmp_file" "${target_lib_dir}/%s" || { rm -f "$tmp_file"; return 1; }\n\n' "$lib_name"
  done
  printf '}\n'
  printf '# --- END EMBEDDED RELEASE ASSETS ---\n'
} > "$EMBED_HELPERS"

# 4. Build standalone dist/install.sh.
INST_REPL="${TMP_DIR}/install_replacement.sh"
{
  printf '# Bundled release artifact generated deterministically by scripts/bundle.sh (v%s)\n' "$RELEASE_VERSION"
  cat "$INLINED_LIBS"
  cat "$EMBED_HELPERS"
} > "$INST_REPL"

STAGED_INST="${TMP_DIR}/install.sh"
_build_with_replacement \
  "${REPO_ROOT}/install.sh" \
  "# --- BEGIN LIB SOURCES ---" \
  "# --- END LIB SOURCES ---" \
  "$INST_REPL" \
  "$STAGED_INST"
chmod 0755 "$STAGED_INST"
bash -n "$STAGED_INST" || _die "Bundled dist/install.sh failed bash -n syntax check."

# 5. Compute primary BLAKE2b-256 and secondary SHA-256 digests + byte sizes.
CLI_B2="$(_blake2b256_file "$STAGED_CLI")"
CLI_SHA="$(_sha256_file "$STAGED_CLI")"
CLI_BYTES="$(wc -c < "$STAGED_CLI" | tr -d '[:space:]')"

INST_B2="$(_blake2b256_file "$STAGED_INST")"
INST_SHA="$(_sha256_file "$STAGED_INST")"
INST_BYTES="$(wc -c < "$STAGED_INST" | tr -d '[:space:]')"

STAGED_B2SUMS="${TMP_DIR}/BLAKE2BSUMS"
{
  printf '%s  arc-node\n' "$CLI_B2"
  printf '%s  install.sh\n' "$INST_B2"
} > "$STAGED_B2SUMS"

STAGED_SHASUMS="${TMP_DIR}/SHA256SUMS"
{
  printf '%s  arc-node\n' "$CLI_SHA"
  printf '%s  install.sh\n' "$INST_SHA"
} > "$STAGED_SHASUMS"

CLI_FP="$(_short_fingerprint "$CLI_SHA")"
INST_FP="$(_short_fingerprint "$INST_SHA")"

STAGED_FP="${TMP_DIR}/FINGERPRINT"
{
  printf '# Arc Node Installer Hash Security Fingerprint (v%s)\n' "$RELEASE_VERSION"
  printf '# Short form is the first 16 hex digits of SHA-256, grouped as XXXX XXXX XXXX XXXX.\n'
  printf '# Compare the installer line against the GitHub Release, README, or arcxbt.com.\n'
  printf 'install.sh  %s  %s\n' "$INST_FP" "$INST_SHA"
  printf 'arc-node    %s  %s\n' "$CLI_FP" "$CLI_SHA"
} > "$STAGED_FP"

STAGED_JSON="${TMP_DIR}/checksums.json"
cat <<EOF_MANIFEST > "$STAGED_JSON"
{
  "schema_version": 1,
  "version": "${RELEASE_VERSION}",
  "primary_algorithm": "blake2b-256",
  "secondary_algorithm": "sha256",
  "fingerprint_algorithm": "sha256-16",
  "repository": "buildquietly11/arc-node-installer",
  "knots_version": "${KNOTS_VER}",
  "ratum_version": "${RATUM_VER}",
  "assets": {
    "arc-node": {
      "blake2b_256": "${CLI_B2}",
      "sha256": "${CLI_SHA}",
      "fingerprint": "${CLI_FP}",
      "size_bytes": ${CLI_BYTES}
    },
    "install.sh": {
      "blake2b_256": "${INST_B2}",
      "sha256": "${INST_SHA}",
      "fingerprint": "${INST_FP}",
      "size_bytes": ${INST_BYTES}
    }
  }
}
EOF_MANIFEST

if command -v jq >/dev/null 2>&1; then
  jq -e . "$STAGED_JSON" >/dev/null || _die "Generated checksums.json is invalid JSON."
fi

# 6. Atomically install outputs into OUT_DIR.
mkdir -p "$OUT_DIR" || _die "Failed to create ${OUT_DIR}"
for pair in "arc-node:0755" "install.sh:0755" "BLAKE2BSUMS:0644" "SHA256SUMS:0644" "FINGERPRINT:0644" "checksums.json:0644"; do
  fname="${pair%:*}"
  fmode="${pair##*:}"
  out_tmp="$(umask 077; mktemp "${OUT_DIR}/.tmp.XXXXXX")" || _die "mktemp failed in ${OUT_DIR}"
  cp "${TMP_DIR}/${fname}" "$out_tmp" || { rm -f "$out_tmp"; _die "Failed copying ${fname}"; }
  chmod "$fmode" "$out_tmp" || { rm -f "$out_tmp"; _die "Failed chmod ${fname}"; }
  mv -f "$out_tmp" "${OUT_DIR}/${fname}" || { rm -f "$out_tmp"; _die "Failed moving ${fname}"; }
done

# 7. Self-verify manifests in OUT_DIR.
(
  cd "$OUT_DIR" || exit 1
  "$B2SUM_BIN" -l 256 -c BLAKE2BSUMS >/dev/null
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c SHA256SUMS >/dev/null
  else
    shasum -a 256 -c SHA256SUMS >/dev/null
  fi
) || _die "Checksum self-verification failed in ${OUT_DIR}."

printf '[bundle][OK] Built v%s release assets in %s\n' "$RELEASE_VERSION" "$OUT_DIR"
printf '  install.sh  BLAKE2b-256 : %s (%s bytes)\n' "$INST_B2" "$INST_BYTES"
printf '  install.sh  SHA-256     : %s\n' "$INST_SHA"
printf '  install.sh  fingerprint : %s\n' "$INST_FP"
printf '  arc-node    BLAKE2b-256 : %s (%s bytes)\n' "$CLI_B2" "$CLI_BYTES"
printf '  arc-node    SHA-256     : %s\n' "$CLI_SHA"
printf '  arc-node    fingerprint : %s\n' "$CLI_FP"
