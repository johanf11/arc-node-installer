#!/usr/bin/env bash
# lib/checksums.sh — Pinned upstream binary manifest, SHA-256 verification,
# bsdtar-safe extraction, and Apple Silicon arm64 quarantine/codesign prep.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.
# Safe to source without side effects.

if [ "${_ARC_LIB_CHECKSUMS_LOADED:-0}" = "1" ]; then
  return 0 2>/dev/null || true
fi
_ARC_LIB_CHECKSUMS_LOADED=1

ARC_KNOTS_VERSION="29.4.3.knots20260508"
ARC_RATUM_VERSION="0.1.74"
ARC_KNOTS_BASE_URL="https://bitcoinknots.org/files/29.x/${ARC_KNOTS_VERSION}"
ARC_RATUM_BASE_URL="https://github.com/iohzrd/ratum/releases/download/v${ARC_RATUM_VERSION}"
ARC_RATUM_COMMIT="b9ea9f605eba9ba5c7642aff1ceafa5ce4b8f62d"
export ARC_KNOTS_VERSION ARC_RATUM_VERSION ARC_KNOTS_BASE_URL ARC_RATUM_BASE_URL ARC_RATUM_COMMIT

_arc_norm_os() {
  local raw
  raw="$(LC_ALL=C printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  case "$raw" in
    macos|darwin) printf 'macos' ;;
    linux) printf 'linux' ;;
    *) return 1 ;;
  esac
}

_arc_norm_arch() {
  local raw
  raw="$(LC_ALL=C printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  case "$raw" in
    arm64|aarch64) printf 'arm64' ;;
    x86_64|amd64) printf 'x86_64' ;;
    *) return 1 ;;
  esac
}

arc_knots_asset() {
  local os arch filename sha256
  os="$(_arc_norm_os "${1:-}")" || {
    printf 'Unsupported OS for Bitcoin Knots asset: %s\n' "${1:-}" >&2
    return 1
  }
  arch="$(_arc_norm_arch "${2:-}")" || {
    printf 'Unsupported architecture for Bitcoin Knots asset: %s\n' "${2:-}" >&2
    return 1
  }

  case "${os}/${arch}" in
    macos/arm64)
      filename="bitcoin-${ARC_KNOTS_VERSION}-arm64-apple-darwin.tar.gz"
      sha256="5c1a8a4df75acde2f15accc4358c678c3597b0244206ba472774e10cf9e86115"
      ;;
    macos/x86_64)
      filename="bitcoin-${ARC_KNOTS_VERSION}-x86_64-apple-darwin.tar.gz"
      sha256="43fc171bba9b54944b69790ea77bb81b4214ec1f8b54862dd927a380fbcb9d57"
      ;;
    linux/x86_64)
      filename="bitcoin-${ARC_KNOTS_VERSION}-x86_64-linux-gnu.tar.gz"
      sha256="4c67f1139b668fc3b98e339dd16112c636b2c0f42c2294b98fb92d1d27943e24"
      ;;
    linux/arm64)
      filename="bitcoin-${ARC_KNOTS_VERSION}-aarch64-linux-gnu.tar.gz"
      sha256="ec968672b3733751c09f3805987bd1962a4a033737d4d9334328f77298b5d7b0"
      ;;
    *)
      printf 'No pinned Bitcoin Knots asset for %s/%s\n' "$os" "$arch" >&2
      return 1
      ;;
  esac

  printf '%s/%s %s %s\n' "$ARC_KNOTS_BASE_URL" "$filename" "$filename" "$sha256"
  return 0
}

arc_ratum_asset() {
  local os arch filename sha256
  os="$(_arc_norm_os "${1:-}")" || {
    printf 'Unsupported OS for ratum-gateway asset: %s\n' "${1:-}" >&2
    return 1
  }
  arch="$(_arc_norm_arch "${2:-}")" || {
    printf 'Unsupported architecture for ratum-gateway asset: %s\n' "${2:-}" >&2
    return 1
  }

  case "${os}/${arch}" in
    macos/arm64)
      filename="ratum-gateway-${ARC_RATUM_VERSION}-aarch64-macos.tar.gz"
      sha256="147da6b714159f65bc201c635f6429e7cae51fc3c08b5f184378baa0763ac8e7"
      ;;
    macos/x86_64)
      filename="ratum-gateway-${ARC_RATUM_VERSION}-x86_64-macos.tar.gz"
      sha256="078696066543998682533bad698e5a17466cbe5c4f8c4fdb14281f90a634d7dd"
      ;;
    linux/x86_64)
      filename="ratum-gateway-${ARC_RATUM_VERSION}-x86_64-linux-musl.tar.gz"
      sha256="e55e92502fba17923023dd9550c8fa601d1680b4fc233035465765587eb71c15"
      ;;
    linux/arm64)
      filename="ratum-gateway-${ARC_RATUM_VERSION}-aarch64-linux-musl.tar.gz"
      sha256="281b3b111ac6958530cad507fb3b6ef6d61621bf68225778a1d6c4d776d45d98"
      ;;
    *)
      printf 'No pinned ratum-gateway asset for %s/%s\n' "$os" "$arch" >&2
      return 1
      ;;
  esac

  printf '%s/%s %s %s\n' "$ARC_RATUM_BASE_URL" "$filename" "$filename" "$sha256"
  return 0
}

arc_sha256_file() {
  local target="${1:-}"
  if [ -z "$target" ] || [ ! -f "$target" ]; then
    printf 'SHA-256 error: file not found: %s\n' "$target" >&2
    return 1
  fi

  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$target" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$target" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$target" | awk '{print $NF}' | tr '[:upper:]' '[:lower:]'
  else
    printf 'SHA-256 error: neither sha256sum, shasum, nor openssl is installed.\n' >&2
    return 1
  fi
}

arc_verify_sha256() {
  local target="${1:-}"
  local expected="${2:-}"
  local expected_lc actual_lc

  expected_lc="$(LC_ALL=C printf '%s' "$expected" | tr '[:upper:]' '[:lower:]')"
  if ! [[ "$expected_lc" =~ ^[0-9a-f]{64}$ ]]; then
    printf 'SHA-256 error: invalid expected digest format.\n' >&2
    return 1
  fi

  actual_lc="$(arc_sha256_file "$target")" || return 1
  if [ "$actual_lc" != "$expected_lc" ]; then
    printf 'SHA-256 MISMATCH for %s — refusing to install a tampered or unexpected file.\n' "$(basename "$target")" >&2
    printf '  expected: %s\n' "$expected_lc" >&2
    printf '  actual  : %s\n' "$actual_lc" >&2
    printf '  expected fingerprint: %s\n' "$(arc_short_fingerprint "$expected_lc")" >&2
    printf '  actual fingerprint  : %s\n' "$(arc_short_fingerprint "$actual_lc")" >&2
    return 1
  fi
  return 0
}

# Short human-readable Hash Security Fingerprint: first 16 hex chars of a
# SHA-256 digest, grouped as XXXX XXXX XXXX XXXX for website/README comparison.
arc_short_fingerprint() {
  local digest digest_lc
  digest="${1:-}"
  digest_lc="$(LC_ALL=C printf '%s' "$digest" | tr '[:upper:]' '[:lower:]')"
  if ! [[ "$digest_lc" =~ ^[0-9a-f]{64}$ ]]; then
    printf 'Fingerprint error: expected a 64-character SHA-256 hex digest.\n' >&2
    return 1
  fi
  printf '%s %s %s %s\n' \
    "${digest_lc:0:4}" \
    "${digest_lc:4:4}" \
    "${digest_lc:8:4}" \
    "${digest_lc:12:4}"
}

arc_file_fingerprint() {
  local target="${1:-}"
  local sha
  sha="$(arc_sha256_file "$target")" || return 1
  arc_short_fingerprint "$sha"
}

arc_blake2b256_file() {
  local target="${1:-}"
  local cand=""
  if [ -z "$target" ] || [ ! -f "$target" ]; then
    printf 'BLAKE2b-256 error: file not found: %s\n' "$target" >&2
    return 1
  fi

  for cand in \
    "$(command -v b2sum 2>/dev/null || true)" \
    "$(command -v gb2sum 2>/dev/null || true)" \
    "/opt/homebrew/opt/coreutils/libexec/gnubin/b2sum" \
    "/usr/local/opt/coreutils/libexec/gnubin/b2sum"
  do
    if [ -n "$cand" ] && [ -x "$cand" ]; then
      "$cand" -l 256 "$target" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
      return 0
    fi
  done

  printf 'BLAKE2b-256 error: b2sum is not installed.\n' >&2
  return 1
}

arc_print_verified_digest() {
  local label="${1:-file}"
  local target="${2:-}"
  local sha fp
  sha="$(arc_sha256_file "$target")" || return 1
  fp="$(arc_short_fingerprint "$sha")" || return 1
  printf '  %s SHA-256     : %s\n' "$label" "$sha"
  printf '  %s fingerprint : %s\n' "$label" "$fp"
}

arc_prepare_macos_binary() {
  local bin_path="${1:-}"
  local uname_s="${ARC_TEST_UNAME_S:-$(uname -s 2>/dev/null || printf '')}"
  local uname_m="${ARC_TEST_UNAME_M:-$(uname -m 2>/dev/null || printf '')}"
  local signed=0

  if [ -n "$bin_path" ] && [ -L "$bin_path" ]; then
    printf 'Binary prep error: refusing to prepare symlink: %s\n' "$bin_path" >&2
    return 1
  fi
  if [ -z "$bin_path" ] || [ ! -f "$bin_path" ]; then
    printf 'Binary prep error: file not found: %s\n' "$bin_path" >&2
    return 1
  fi

  chmod 0755 "$bin_path"

  if [ "$uname_s" != "Darwin" ]; then
    return 0
  fi

  if command -v xattr >/dev/null 2>&1; then
    if xattr -p com.apple.quarantine "$bin_path" >/dev/null 2>&1; then
      printf 'Notice: clearing macOS quarantine attribute on %s\n' "$(basename "$bin_path")" >&2
      xattr -d com.apple.quarantine "$bin_path" 2>/dev/null || true
    fi
  fi

  if [ "$uname_m" = "arm64" ] || [ "$uname_m" = "aarch64" ]; then
    if command -v codesign >/dev/null 2>&1; then
      if ! codesign -v "$bin_path" >/dev/null 2>&1; then
        printf 'Notice: applying ad-hoc signature to %s for Apple Silicon execution\n' "$(basename "$bin_path")" >&2
        codesign --force --sign - "$bin_path" >/dev/null 2>&1 || true
        signed=1
      fi
    fi

    if ! "$bin_path" --version >/dev/null 2>&1; then
      if [ "$signed" -eq 0 ] && command -v codesign >/dev/null 2>&1; then
        printf 'Notice: retrying %s after ad-hoc codesign for Apple Silicon\n' "$(basename "$bin_path")" >&2
        codesign --force --sign - "$bin_path" >/dev/null 2>&1 || true
      fi
      if ! "$bin_path" --version >/dev/null 2>&1; then
        printf 'Error: %s failed --version smoke test on macOS arm64.\n' "$(basename "$bin_path")" >&2
        return 1
      fi
    fi
  else
    if ! "$bin_path" --version >/dev/null 2>&1; then
      printf 'Error: %s failed --version smoke test on macOS x86_64.\n' "$(basename "$bin_path")" >&2
      return 1
    fi
  fi

  return 0
}

arc_download_and_verify() {
  local url="${1:-}"
  local filename="${2:-}"
  local expected_sha256="${3:-}"
  local dest_dir="${4:-}"
  shift 4 2>/dev/null || true

  local wanted_bins=()
  if [ "$#" -gt 0 ]; then
    wanted_bins=("$@")
  fi

  if [ -z "$url" ] || [ -z "$filename" ] || [ -z "$expected_sha256" ] || [ -z "$dest_dir" ]; then
    printf 'Usage: arc_download_and_verify <url> <filename> <expected_sha256> <dest_dir> [binary_names...]\n' >&2
    return 1
  fi

  case "$filename" in
    */*|..|.)
      printf 'Refusing unsafe archive filename: %s\n' "$filename" >&2
      return 1
      ;;
  esac

  case "$url" in
    https://*)
      ;;
    file://*)
      if [ "${ARC_ALLOW_FILE_URL:-0}" != "1" ]; then
        printf 'Refusing file:// URL without ARC_ALLOW_FILE_URL=1 (tests only).\n' >&2
        return 1
      fi
      ;;
    *)
      printf 'Refusing non-HTTPS download URL: %s\n' "$url" >&2
      return 1
      ;;
  esac

  ( umask 077; mkdir -p "$dest_dir" ) || return 1

  # Run download/verify/extract in a subshell so EXIT trap always cleans tmp_dir
  # without overwriting caller traps.
  (
    set -euo pipefail
    local tmp_dir archive_path extract_dir found_path target_path stage_path bin_name
    local installed_count=0
    local default_bins=("bitcoind" "bitcoin-cli" "ratum-gateway")
    local candidate_bins=()
    local curl_proto=()

    tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt.XXXXXX")" || exit 1
    trap 'rm -rf "$tmp_dir"' EXIT INT TERM

    archive_path="${tmp_dir}/${filename}"
    extract_dir="${tmp_dir}/extract"
    ( umask 077; mkdir -p "$extract_dir" ) || exit 1

    case "$url" in
      https://*)
        curl_proto=(--proto '=https' --proto-redir '=https')
        ;;
    esac

    curl "${curl_proto[@]+"${curl_proto[@]}"}" -fsSL --retry 3 --retry-delay 2 \
      --connect-timeout 15 --max-time 600 -o "$archive_path" "$url" || exit 1

    if ! arc_verify_sha256 "$archive_path" "$expected_sha256"; then
      printf 'Aborting: checksum verification failed for %s. The download was not extracted or installed.\n' "$filename" >&2
      exit 1
    fi
    printf 'SHA-256 verified for %s\n' "$filename"
    printf '  SHA-256     : %s\n' "$(arc_sha256_file "$archive_path")"
    printf '  fingerprint : %s\n' "$(arc_file_fingerprint "$archive_path")"

    # Reject Tar-Slip archives (absolute paths or ".." traversal segments) before extracting.
    tar -tzf "$archive_path" > "${tmp_dir}/listing" || exit 1
    if LC_ALL=C awk '/^\// || /(^|\/)\.\.(\/|$)/ {bad=1} END{exit bad ? 0 : 1}' "${tmp_dir}/listing"; then
      printf 'Refusing archive %s: contains absolute or ".." path traversal entries.\n' "$filename" >&2
      exit 1
    fi

    # bsdtar-safe extraction: unpack fully into temp dir, never use GNU --wildcards.
    tar -xzf "$archive_path" -C "$extract_dir" || exit 1

    if [ "${#wanted_bins[@]}" -gt 0 ]; then
      candidate_bins=("${wanted_bins[@]}")
    else
      candidate_bins=("${default_bins[@]}")
    fi

    for bin_name in "${candidate_bins[@]+"${candidate_bins[@]}"}"; do
      found_path="$(find "$extract_dir" -type f -name "$bin_name" | awk 'NR==1{p=$0} END{print p}')" || exit 1
      if [ -n "$found_path" ]; then
        target_path="${dest_dir}/${bin_name}"
        stage_path="$( umask 077; mktemp "${dest_dir}/.tmp.XXXXXX" )" || exit 1
        cp "$found_path" "$stage_path" || { rm -f "$stage_path"; exit 1; }
        chmod 0755 "$stage_path" || { rm -f "$stage_path"; exit 1; }
        arc_prepare_macos_binary "$stage_path" || { rm -f "$stage_path"; exit 1; }
        mv -f "$stage_path" "$target_path" || { rm -f "$stage_path"; exit 1; }
        installed_count=$(( installed_count + 1 ))
      elif [ "${#wanted_bins[@]}" -gt 0 ]; then
        printf 'Expected binary "%s" not found in archive %s\n' "$bin_name" "$filename" >&2
        exit 1
      fi
    done

    # Generic fallback for test archives with custom binary names when none specified.
    if [ "$installed_count" -eq 0 ] && [ "${#wanted_bins[@]}" -eq 0 ]; then
      while IFS= read -r found_path; do
        [ -n "$found_path" ] || continue
        bin_name="$(basename "$found_path")"
        target_path="${dest_dir}/${bin_name}"
        stage_path="$( umask 077; mktemp "${dest_dir}/.tmp.XXXXXX" )" || exit 1
        cp "$found_path" "$stage_path" || { rm -f "$stage_path"; exit 1; }
        chmod 0755 "$stage_path" || { rm -f "$stage_path"; exit 1; }
        arc_prepare_macos_binary "$stage_path" || { rm -f "$stage_path"; exit 1; }
        mv -f "$stage_path" "$target_path" || { rm -f "$stage_path"; exit 1; }
        installed_count=$(( installed_count + 1 ))
      done <<EOF_ARC_FILES
$(find "$extract_dir" -type f -perm -0100 | sort)
EOF_ARC_FILES
    fi

    if [ "$installed_count" -eq 0 ]; then
      printf 'No installable binaries found in archive %s\n' "$filename" >&2
      exit 1
    fi
  )
}

arc_verify_knots_gpg() {
  local sha_file="${1:-}"
  local sig_file="${2:-}"
  local gpg_out=""
  local gpg_rc=0

  if [ -z "$sha_file" ] || [ ! -f "$sha_file" ] || [ -z "$sig_file" ] || [ ! -f "$sig_file" ]; then
    printf 'GPG verification error: checksum or signature file missing.\n' >&2
    return 1
  fi

  if ! command -v gpg >/dev/null 2>&1; then
    printf 'Notice: gpg not installed; skipping optional SHA256SUMS.asc verification.\n' >&2
    return 0
  fi

  gpg_out="$(gpg --status-fd 1 --batch --verify "$sig_file" "$sha_file" 2>/dev/null)" || gpg_rc=$?
  case "$gpg_out" in
    *GOODSIG*)
      return 0
      ;;
    *BADSIG*)
      printf 'GPG verification FAILED: signature mismatch (BADSIG).\n' >&2
      return 1
      ;;
    *NO_PUBKEY*)
      printf 'Notice: maintainer GPG key not in keyring; skipping optional GPG check (SHA-256 pinning still enforced).\n' >&2
      return 0
      ;;
  esac
  if [ "$gpg_rc" -ne 0 ]; then
    printf 'GPG verification FAILED: invalid or corrupted signature.\n' >&2
    return 1
  fi
  return 0
}
