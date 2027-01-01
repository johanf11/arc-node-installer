#!/usr/bin/env bash
# install.sh — Sovereign XBT (Blake2b) Bitcoin Knots 29.4.3+ & ratum-gateway installer
# for Arc Mining Pool (https://github.com/buildquietly11/arc-node-installer).
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

_arc_detect_script_dir() {
  local self="${1:-}"
  case "$self" in
    ""|bash|*/bash|sh|*/sh|-bash|-sh|-|main)
      printf ''
      return 0
      ;;
  esac
  if [ -f "$self" ]; then
    CDPATH='' cd -- "$(dirname -- "$self")" && pwd -P
  else
    printf ''
  fi
}

SCRIPT_DIR="$(_arc_detect_script_dir "${0:-}")"

# --- BEGIN LIB SOURCES ---
# shellcheck source=lib/address.sh
. "${SCRIPT_DIR}/lib/address.sh"
# shellcheck source=lib/hardware.sh
. "${SCRIPT_DIR}/lib/hardware.sh"
# shellcheck source=lib/checksums.sh
. "${SCRIPT_DIR}/lib/checksums.sh"
# shellcheck source=lib/config_gen.sh
. "${SCRIPT_DIR}/lib/config_gen.sh"
# shellcheck source=lib/presets.sh
. "${SCRIPT_DIR}/lib/presets.sh"
# shellcheck source=lib/service.sh
. "${SCRIPT_DIR}/lib/service.sh"
# shellcheck source=lib/tunnel.sh
. "${SCRIPT_DIR}/lib/tunnel.sh"
# shellcheck source=lib/status_push.sh
. "${SCRIPT_DIR}/lib/status_push.sh"
# --- END LIB SOURCES ---

# ANSI helpers — cleanly degrade when NO_COLOR=1 or stdout is non-interactive.
if [ "${NO_COLOR:-}" = "1" ] || [ ! -t 1 ]; then
  _C_RESET=""
  _C_BOLD=""
  _C_ACCENT=""
  _C_DIM=""
  _C_OK=""
  _C_WARN=""
  _C_ERR=""
else
  _C_RESET=$'\033[0m'
  _C_BOLD=$'\033[1m'
  _C_ACCENT=$'\033[38;5;202m'
  _C_DIM=$'\033[2m'
  _C_OK=$'\033[32m'
  _C_WARN=$'\033[33m'
  _C_ERR=$'\033[31m'
fi

_log_info() {
  printf '%s%s%s\n' "$_C_BOLD" "$1" "$_C_RESET"
}

_log_ok() {
  printf '%s[OK]%s %s\n' "$_C_OK" "$_C_RESET" "$1"
}

_log_warn() {
  printf '%s[WARN]%s %s\n' "$_C_WARN" "$_C_RESET" "$1" >&2
}

_log_err() {
  printf '%s[ERROR]%s %s\n' "$_C_ERR" "$_C_RESET" "$1" >&2
}

usage() {
  cat <<'EOF_USAGE'
Arc Node Installer — Sovereign XBT (Blake2b) Bitcoin Knots & DATUM Gateway

Usage:
  bash install.sh [options]

Options:
  --mode <local|vps>                Deployment profile (default: local)
  --address <bc1...|1...|3...>      Public XBT/Bitcoin mainnet receiving address
  --worker <name>                   Worker identifier (default: sanitized hostname)
  --hash-source <spot-hash|lan-asic|local-miner|vps>
                                    Primary Blake2b hashrate source
  --hash-tier <starter|small|medium|large>
                                    Hashrate size preset for share difficulty
  --pool-mode <pool|solo>           Default: pool (solo builds templates locally only)
  --pool-host <host>                Default: datum.arcxbt.com
  --pool-port <port>                Default: 23335
  --pool-pubkey <128-hex>           Arc Pool ratum-prime public key (128 hex chars)
  --enable-charity-split            Enable optional zero-fork 0.5% ~charity modifier (off by default)
  --charity-address <addr>          Override charity receiving address
  --dashboard-url <url>             Default: https://pool-server.vercel.app
  --tunnel <auto|none|custom>       Spot-hash NAT traversal mode
  --tunnel-endpoint <host:port>     Required when --tunnel custom
  --runtime <native|docker>         Default: native (verified static binaries)
  --build-from-source               Build ratum-gateway locally via Cargo (v0.1.74)
  --config-dir <path>               Default: ~/.arcxbt (local) or /etc/arcxbt (vps)
  --prune-mb <mb>                   Override prune cap (0 = full node; min 550 if > 0)
  --allow-legacy-xbt-prefix         Test/migration flag only (accepts xbt1... mock)
  --no-telemetry                    Disable outbound paired status heartbeat (ADR-009)
  --no-browser                      Print paired Vercel URL without auto-opening browser
  --skip-download                   Write configs without downloading runtime binaries
  --no-launch                       Write configs/install binaries without starting services
  --dry-run                         Validate inputs & print planned actions (no writes)
  --non-interactive                 Fail fast on missing flags instead of prompting
  --template-preset <id>            Block-template preset (default: arc-standard)
  --template-config <path>          Custom preset JSON, required when --template-preset custom
  --print-fingerprint               Print this installer's Hash Security Fingerprint and exit
  -h, --help                        Print this help message
EOF_USAGE
}

_arc_installer_self_path() {
  if [ -n "${SCRIPT_DIR:-}" ] && [ -f "${SCRIPT_DIR}/install.sh" ]; then
    printf '%s\n' "${SCRIPT_DIR}/install.sh"
    return 0
  fi
  case "${0:-}" in
    ""|bash|*/bash|sh|*/sh|-bash|-sh|-|main)
      return 1
      ;;
  esac
  if [ -f "$0" ]; then
    printf '%s\n' "$0"
    return 0
  fi
  return 1
}

_print_hash_security_fingerprint() {
  local self_path sha fp
  printf '\n%sHash Security Fingerprint%s\n' "$_C_BOLD" "$_C_RESET"
  if self_path="$(_arc_installer_self_path)"; then
    sha="$(arc_sha256_file "$self_path")" || return 1
    fp="$(arc_short_fingerprint "$sha")" || return 1
    printf '  Installer     : %s\n' "$fp"
    printf '  SHA-256       : %s\n' "$sha"
    printf '  Compare with  : SHA256SUMS / FINGERPRINT on the GitHub Release, README, or arcxbt.com\n'
  else
    printf '  Installer     : unavailable (this session was piped from stdin)\n'
    printf '  Next step     : download install.sh, then run: shasum -a 256 install.sh\n'
    printf '                  Compare the digest and fingerprint against SHA256SUMS before executing.\n'
  fi
  printf '  Upstream pins : Bitcoin Knots %s · ratum-gateway v%s (SHA-256 verified before extract)\n\n' \
    "$ARC_KNOTS_VERSION" "$ARC_RATUM_VERSION"
}

_read_default_pool_pubkey() {
  local val=""
  if [ -n "$SCRIPT_DIR" ] && [ -r "${SCRIPT_DIR}/config/pools.json" ]; then
    if command -v jq >/dev/null 2>&1; then
      val="$(jq -r '.profiles.arc_primary.pool_pubkey // empty' "${SCRIPT_DIR}/config/pools.json" 2>/dev/null || true)"
    else
      val="$(awk '/"arc_primary"/{in_arc=1} in_arc && /"pool_pubkey"/{split($0,a,"\""); print a[4]; exit}' "${SCRIPT_DIR}/config/pools.json" 2>/dev/null || true)"
    fi
  elif type _arc_read_embedded_pools_field >/dev/null 2>&1; then
    val="$(_arc_read_embedded_pools_field pool_pubkey 2>/dev/null || true)"
  fi
  printf '%s' "${val:-$ARC_PLACEHOLDER_POOL_PUBKEY}"
}

_read_default_charity_address() {
  local val=""
  if [ -n "$SCRIPT_DIR" ] && [ -r "${SCRIPT_DIR}/config/pools.json" ]; then
    if command -v jq >/dev/null 2>&1; then
      val="$(jq -r '.profiles.arc_primary.optional_charity_split.address // empty' "${SCRIPT_DIR}/config/pools.json" 2>/dev/null || true)"
    fi
  elif type _arc_read_embedded_pools_field >/dev/null 2>&1; then
    val="$(_arc_read_embedded_pools_field charity_address 2>/dev/null || true)"
  fi
  printf '%s' "$val"
}

_print_economics_and_card() {
  local display_host display_port display_worker
  local worker_suffix=""

  if [ "$ARC_TUNNEL_MODE" = "custom" ] && [ -n "$ARC_TUNNEL_ENDPOINT" ]; then
    display_host="${ARC_TUNNEL_ENDPOINT%:*}"
    display_port="${ARC_TUNNEL_ENDPOINT##*:}"
  elif [ "$ARC_HASH_SOURCE" = "lan-asic" ]; then
    display_host="$(arc_detect_lan_ip)"
    display_port="$ARC_STRATUM_LISTEN_PORT"
  elif [ "$ARC_HASH_SOURCE" = "spot-hash" ] && [ "$ARC_TUNNEL_MODE" = "auto" ]; then
    if [ -n "$ARC_TUNNEL_ENDPOINT" ]; then
      display_host="${ARC_TUNNEL_ENDPOINT%:*}"
      display_port="${ARC_TUNNEL_ENDPOINT##*:}"
    else
      display_host="${ARC_DEFAULT_TUNNEL_RELAY_HOST:-ingress.arcxbt.com}"
      display_port="<assigned-port>"
    fi
  elif [ "$ARC_MODE" = "vps" ]; then
    display_host="<your-vps-public-ip>"
    display_port="$ARC_STRATUM_LISTEN_PORT"
  else
    display_host="$ARC_STRATUM_LISTEN_ADDR"
    display_port="$ARC_STRATUM_LISTEN_PORT"
  fi

  if [ "$ARC_ENABLE_CHARITY_SPLIT" = "true" ]; then
    worker_suffix="~charity"
  fi
  display_worker="${ARC_ADDRESS}.${ARC_WORKER}${worker_suffix}"

  local failover_section=""
  if [ "${ARC_POOL_MODE}" != "solo" ]; then
    failover_section="$(arc_failover_summary "${ARC_POOL_MODE}" "$display_worker")

"
  fi

  local paired_section=""
  if [ "${ARC_TELEMETRY_DISABLED:-false}" != "true" ] && [ -n "${ARC_NODE_PAIR_CODE:-}" ]; then
    paired_section="  PAIRED 4-LIGHT NODE DASHBOARD (Code: ${ARC_NODE_PAIR_CODE}):
    ${ARC_DASHBOARD_URL%/}/my-node?code=${ARC_NODE_PAIR_CODE}

"
  fi

  cat <<EOF_CARD

================================================================================
  ARC MINING POOL — SOVEREIGN NODE CONFIGURATION SUMMARY
================================================================================
  Node & Gateway     : Bitcoin Knots ${ARC_KNOTS_VERSION} (Blake2b)
                       ratum-gateway v${ARC_RATUM_VERSION} (Block Template Sovereignty ON)
  Mode               : DATUM (your node builds your blocks) · Preset: ${ARC_TEMPLATE_PRESET_NAME:-Arc Standard}
  Pool Mode          : ${ARC_POOL_MODE} (${ARC_POOL_HOST:-local-solo}:${ARC_POOL_PORT} · $(arc_datum_fee_phrase "${ARC_POOL_MODE}"))
  Payout Address     : ${ARC_ADDRESS} (${ARC_ADDRESS_TYPE}, zero private keys stored)
  Coinbase Maturity  : 25,920 blocks (~180.0d nominal / ~194.4d obs., from #979,919)

  BEFORE YOU RENT (Reference Benchmarks — Cached Fallback):
    Network Baseline : ~42.32 PH/s · 3.125 - 3.133 XBT (subsidy + tx fees)
    Intrinsic Yield  : ~2,710 - 2,760 sats/TH/day (100% uptime, 0% fee)
    Max Bid Ceiling  : <= 3,252 - 3,312 sats/TH/day (+20% cap; 3% fee, 75-90% eff.)
    Pool vs Solo     : At 100 TH/s, solo E[T] ~70.5h. Pooling smooths variance.

  --- COPY INTO MININGRIGRENTALS (Blake2b) / TIDEHASH / ASIC ---
    Stratum URL : stratum+tcp://${display_host}:${display_port}
    Pool Host   : ${display_host}
    Port        : ${display_port}
    Workername  : ${display_worker}
    Password    : ${ARC_MRR_PASSWORD_HINT}
  ---------------------------------------------------------------------------

${failover_section}${paired_section}  DASHBOARD LINK:
    ${ARC_DASHBOARD_URL%/}/?miner=${ARC_ADDRESS}
================================================================================
EOF_CARD
}

_print_hardware_banner() {
  local wsl_note=""
  local batt_note="AC / Desktop"
  if [ "$ARC_IS_WSL" = "true" ]; then
    wsl_note=" (WSL2)"
  fi
  if [ "$ARC_HAS_BATTERY" = "true" ]; then
    batt_note="Battery detected (laptop-friendly tuning)"
  fi

  printf '\n%s%s=== Arc Node Installer (XBT Blake2b) ===%s\n' "$_C_BOLD" "$_C_ACCENT" "$_C_RESET"
  printf '%sSovereign pruned Bitcoin Knots %s + ratum-gateway v%s%s\n\n' "$_C_DIM" "$ARC_KNOTS_VERSION" "$ARC_RATUM_VERSION" "$_C_RESET"
  _log_info "Hardware Preflight"
  printf '  System      : %s (%s)%s\n' "$ARC_DISTRO" "$ARC_ARCH" "$wsl_note"
  printf '  CPU / RAM   : %s · %s cores · %s MB RAM\n' "$ARC_CPU_BRAND" "$ARC_CPU_CORES" "$ARC_RAM_MB"
  printf '  Disk / Power: %s GB free · %s\n' "$ARC_DISK_FREE_GB" "$batt_note"
  printf '  Install Dir : %s\n\n' "$ARC_CONFIG_DIR"
}

# Hostname / IPv4 / bracketed IPv6 ([::1]). Rejects leading '-' and unbracketed ':'.
_is_valid_host() {
  local h="${1:-}"
  local re_host='^[A-Za-z0-9][A-Za-z0-9._-]*$'
  local re_v6='^\[[0-9A-Fa-f:.]+\]$'
  [ -n "$h" ] || return 1
  [[ "$h" =~ $re_host ]] && return 0
  [[ "$h" =~ $re_v6 ]] && return 0
  return 1
}

_validate_pool_host() {
  if ! _is_valid_host "${1:-}"; then
    _log_err "Invalid --pool-host: only letters, digits, '.', '_', ':', '-' (or a bracketed IPv6 address) are allowed."
    return 1
  fi
  return 0
}

_validate_dashboard_url() {
  local u="${1:-}"
  local re_url='^https?://[^[:space:][:cntrl:]]+$'
  if ! [[ "$u" =~ $re_url ]]; then
    _log_err "Invalid --dashboard-url: expected an http(s):// URL without whitespace or control characters."
    return 1
  fi
  return 0
}

_validate_config_dir() {
  local d="${1:-}"
  case "$d" in
    *[[:cntrl:]]*)
      _log_err "Invalid --config-dir: newlines and control characters are not allowed."
      return 1
      ;;
  esac
  case "/${d}/" in
    */../*|*/./*)
      _log_err "Invalid --config-dir: relative '.' or '..' segments are not allowed."
      return 1
      ;;
  esac
  return 0
}

_validate_tunnel_endpoint() {
  local ep="$1"
  local host port
  case "$ep" in
    *:*) ;;
    *)
      _log_err "Invalid --tunnel-endpoint: expected <host:port>."
      return 1
      ;;
  esac
  host="${ep%:*}"
  port="${ep##*:}"
  if [ -z "$host" ] || ! [[ "$port" =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
    _log_err "Invalid --tunnel-endpoint: host must be non-empty and port must be 1..65535."
    return 1
  fi
  if ! _is_valid_host "$host"; then
    _log_err "Invalid --tunnel-endpoint host: only letters, digits, '.', '_', ':', '-' (or a bracketed IPv6 address) are allowed."
    return 1
  fi
  return 0
}

_build_ratum_from_source() {
  local dest_bin="${1}/ratum-gateway"
  if ! command -v cargo >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1; then
    _log_err "--build-from-source requires both git and cargo/rustc in PATH."
    return 1
  fi
  (
    set -euo pipefail
    local build_tmp head_sha stage_path
    build_tmp="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt.XXXXXX")" || exit 1
    trap 'rm -rf "$build_tmp"' EXIT INT TERM
    git clone --depth 1 --branch "v${ARC_RATUM_VERSION}" https://github.com/iohzrd/ratum.git "${build_tmp}/ratum" || exit 1
    head_sha="$(git -C "${build_tmp}/ratum" rev-parse HEAD)" || exit 1
    if [ "$head_sha" != "$ARC_RATUM_COMMIT" ]; then
      printf 'Refusing ratum source build: v%s resolved to %s, expected pinned commit %s.\n' \
        "$ARC_RATUM_VERSION" "$head_sha" "$ARC_RATUM_COMMIT" >&2
      exit 1
    fi
    cargo build --release --manifest-path "${build_tmp}/ratum/Cargo.toml" --bin ratum-gateway || exit 1
    stage_path="$( umask 077; mktemp "${1}/.tmp.XXXXXX" )" || exit 1
    cp "${build_tmp}/ratum/target/release/ratum-gateway" "$stage_path" || { rm -f "$stage_path"; exit 1; }
    chmod 0755 "$stage_path" || { rm -f "$stage_path"; exit 1; }
    arc_prepare_macos_binary "$stage_path" || { rm -f "$stage_path"; exit 1; }
    mv -f "$stage_path" "$dest_bin" || { rm -f "$stage_path"; exit 1; }
  )
}

main() {
  local mode="local"
  local address=""
  local worker=""
  local hash_source=""
  local hash_tier=""
  local pool_mode="pool"
  local pool_host="datum.arcxbt.com"
  local pool_port="23335"
  local pool_pubkey=""
  local enable_charity="false"
  local charity_address=""
  local dashboard_url="https://pool-server.vercel.app"
  local tunnel_mode=""
  local tunnel_endpoint=""
  local runtime="native"
  local build_from_source="false"
  local config_dir=""
  local prune_mb=""
  local allow_legacy_xbt="false"
  local no_telemetry="false"
  local no_browser="false"
  local skip_download="${ARC_SKIP_DOWNLOAD:-0}"
  local no_launch="false"
  local dry_run="false"
  local non_interactive="false"
  local interactive="false"
  local print_fingerprint="false"
  local template_preset=""
  local template_config=""
  local template_preset_set="false"

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --mode)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --mode"; return 1; }
        mode="$2"; shift 2 ;;
      --address)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --address"; return 1; }
        address="$2"; shift 2 ;;
      --worker)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --worker"; return 1; }
        worker="$2"; shift 2 ;;
      --hash-source)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --hash-source"; return 1; }
        hash_source="$2"; shift 2 ;;
      --hash-tier)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --hash-tier"; return 1; }
        hash_tier="$2"; shift 2 ;;
      --pool-mode)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --pool-mode"; return 1; }
        pool_mode="$2"; shift 2 ;;
      --pool-host)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --pool-host"; return 1; }
        pool_host="$2"; shift 2 ;;
      --pool-port)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --pool-port"; return 1; }
        pool_port="$2"; shift 2 ;;
      --pool-pubkey)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --pool-pubkey"; return 1; }
        pool_pubkey="$2"; shift 2 ;;
      --enable-charity-split)
        enable_charity="true"; shift ;;
      --charity-address)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --charity-address"; return 1; }
        charity_address="$2"; shift 2 ;;
      --dashboard-url)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --dashboard-url"; return 1; }
        dashboard_url="$2"; shift 2 ;;
      --tunnel)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --tunnel"; return 1; }
        tunnel_mode="$2"; shift 2 ;;
      --tunnel-endpoint)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --tunnel-endpoint"; return 1; }
        tunnel_endpoint="$2"; shift 2 ;;
      --runtime)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --runtime"; return 1; }
        runtime="$2"; shift 2 ;;
      --build-from-source)
        build_from_source="true"; shift ;;
      --config-dir)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --config-dir"; return 1; }
        config_dir="$2"; shift 2 ;;
      --prune-mb)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --prune-mb"; return 1; }
        prune_mb="$2"; shift 2 ;;
      --allow-legacy-xbt-prefix)
        allow_legacy_xbt="true"; shift ;;
      --no-telemetry)
        no_telemetry="true"; shift ;;
      --no-browser)
        no_browser="true"; shift ;;
      --skip-download)
        skip_download="1"; shift ;;
      --no-launch)
        no_launch="true"; shift ;;
      --dry-run)
        dry_run="true"; shift ;;
      --non-interactive)
        non_interactive="true"; shift ;;
      --template-preset)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --template-preset"; return 1; }
        template_preset="$2"; template_preset_set="true"; shift 2 ;;
      --template-config)
        [ "$#" -ge 2 ] || { _log_err "Missing value for --template-config"; return 1; }
        template_config="$2"; shift 2 ;;
      --print-fingerprint)
        print_fingerprint="true"; shift ;;
      -h|--help)
        usage; return 0 ;;
      *)
        _log_err "Unknown option: $1"
        usage >&2
        return 1 ;;
    esac
  done

  if [ -z "$pool_pubkey" ] && [ "$pool_mode" = "pool" ]; then
    pool_pubkey="$(_read_default_pool_pubkey)"
  fi
  if [ "$enable_charity" = "true" ] && [ -z "$charity_address" ]; then
    charity_address="$(_read_default_charity_address)"
  fi

  # --hash-source vps implies --mode vps; resolve before choosing default dirs.
  if [ "$hash_source" = "vps" ]; then
    mode="vps"
  fi

  local custom_config_dir="false"
  if [ -n "$config_dir" ]; then
    _validate_config_dir "$config_dir" || return 1
    custom_config_dir="true"
  elif [ "$mode" = "vps" ]; then
    config_dir="/etc/arcxbt"
  else
    config_dir="${HOME}/.arcxbt"
  fi

  export ARC_CONFIG_DIR="$config_dir"
  export ARC_DRY_RUN="$dry_run"

  if [ "$print_fingerprint" = "true" ]; then
    _print_hash_security_fingerprint
    return 0
  fi

  arc_detect_platform || return 1

  # Determine whether to run the 5-step interactive wizard.
  # Never block when --non-interactive is set, stdin is not a TTY, or --dry-run already has --address.
  if [ "$non_interactive" != "true" ] && [ -t 0 ] && [ -t 1 ]; then
    if [ "$dry_run" != "true" ] || [ -z "$address" ]; then
      interactive="true"
    fi
  fi

  _print_hardware_banner
  _print_hash_security_fingerprint

  # Step 1: Public receiving address
  local addr_type=""
  local addr_args=()
  if [ "$allow_legacy_xbt" = "true" ]; then
    addr_args=("--allow-legacy-xbt-prefix")
  fi

  if [ -z "$address" ]; then
    if [ "$interactive" = "true" ]; then
      _log_info "Step 1 of 5 — Where should mining rewards go?"
      printf '  Enter a public XBT/Bitcoin mainnet address (bc1q..., bc1p..., 1..., or 3...).\n'
      printf '  Never paste a regular BTC exchange deposit address, private key, or seed phrase.\n'
      while [ -z "$address" ]; do
        local candidate=""
        printf '  Public payout address: '
        IFS= read -r candidate || { _log_err "Input closed before address was provided."; return 1; }
        if addr_type="$(arc_validate_address "$candidate" "${addr_args[@]+"${addr_args[@]}"}")"; then
          address="$candidate"
        fi
      done
      printf '\n'
    else
      _log_err "Missing required flag --address <bc1q...|bc1p...|1...|3...>."
      return 1
    fi
  else
    addr_type="$(arc_validate_address "$address" "${addr_args[@]+"${addr_args[@]}"}")" || return 1
  fi

  # Step 2: Worker nickname
  if [ -z "$worker" ]; then
    if [ "$interactive" = "true" ]; then
      local default_worker input_worker
      default_worker="$(arc_sanitize_worker "")"
      _log_info "Step 2 of 5 — Worker nickname"
      printf '  Press Enter to accept default [%s]: ' "$default_worker"
      IFS= read -r input_worker || input_worker=""
      worker="$(arc_sanitize_worker "${input_worker:-$default_worker}")"
      printf '\n'
    else
      worker="$(arc_sanitize_worker "")"
    fi
  else
    worker="$(arc_sanitize_worker "$worker")"
  fi

  # Step 3: Hash source selection
  if [ -z "$hash_source" ]; then
    if [ "$interactive" = "true" ]; then
      local src_choice=""
      _log_info "Step 3 of 5 — Where is your Blake2b hashrate coming from?"
      printf '  [1] Purchased Spot Hash (MiningRigRentals Blake2b / TideHash) [default]\n'
      printf '  [2] Physical Blake2b ASIC on home network (Goldshell SC / Antminer A3 / iBeLink BM-S3)\n'
      printf '  [3] Local GPU / test miner on this computer (Blake2bCudaMiner)\n'
      printf '  [4] Dedicated Cloud Node / VPS (--mode vps)\n'
      printf '  Choose [1-4]: '
      IFS= read -r src_choice || src_choice=""
      case "${src_choice:-1}" in
        1) hash_source="spot-hash" ;;
        2) hash_source="lan-asic" ;;
        3) hash_source="local-miner" ;;
        4) hash_source="vps"; mode="vps" ;;
        *) _log_err "Invalid hash source choice: $src_choice"; return 1 ;;
      esac
      printf '\n'
    elif [ "$mode" = "vps" ]; then
      hash_source="vps"
    else
      hash_source="spot-hash"
    fi
  fi

  if [ "$hash_source" = "vps" ]; then
    mode="vps"
  fi

  # Recompute default config_dir now that mode is final (e.g. interactive Step 3 VPS choice).
  if [ "$custom_config_dir" != "true" ]; then
    if [ "$mode" = "vps" ]; then
      config_dir="/etc/arcxbt"
    else
      config_dir="${HOME}/.arcxbt"
    fi
    export ARC_CONFIG_DIR="$config_dir"
  fi

  # Step 4: Hash size preset
  if [ -z "$hash_tier" ]; then
    if [ "$interactive" = "true" ]; then
      local tier_choice=""
      _log_info "Step 4 of 5 — Roughly how much hashrate will you point?"
      printf '  [1] Starter / Home GPU or Micro (< 10 TH/s)\n'
      printf '  [2] Small Spot Hash Rental (10 - 100 TH/s) [default]\n'
      printf '  [3] Medium Spot Hash Rental (100 - 600 TH/s)\n'
      printf '  [4] Large Spot Hash Rental (600+ TH/s)\n'
      printf '  Choose [1-4]: '
      IFS= read -r tier_choice || tier_choice=""
      case "${tier_choice:-2}" in
        1) hash_tier="starter" ;;
        2) hash_tier="small" ;;
        3) hash_tier="medium" ;;
        4) hash_tier="large" ;;
        *) _log_err "Invalid hash tier choice: $tier_choice"; return 1 ;;
      esac
      printf '\n'
    else
      hash_tier="small"
    fi
  fi

  # Step 5: Spot-hash reachability (only shown for spot-hash)
  if [ -z "$tunnel_mode" ]; then
    if [ "$hash_source" = "spot-hash" ] && [ "$interactive" = "true" ]; then
      local tun_choice=""
      _log_info "Step 5 of 5 — Spot-hash reachability"
      printf '  [1] Automatic Arc Stratum Bridge (outbound TCP tunnel, zero router edits) [default]\n'
      printf '  [2] Router Port Forward / Custom Tunnel (enter public host:port)\n'
      printf '  [3] Local-Only for Now (binds 127.0.0.1:23334 only)\n'
      printf '  Choose [1-3]: '
      IFS= read -r tun_choice || tun_choice=""
      case "${tun_choice:-1}" in
        1) tunnel_mode="auto" ;;
        2)
          tunnel_mode="custom"
          printf '  Public host:port: '
          IFS= read -r tunnel_endpoint || tunnel_endpoint=""
          ;;
        3) tunnel_mode="none" ;;
        *) _log_err "Invalid reachability choice: $tun_choice"; return 1 ;;
      esac
      printf '\n'
    elif [ "$hash_source" = "spot-hash" ]; then
      tunnel_mode="auto"
    else
      tunnel_mode="none"
    fi
  fi

  # Validate remaining flags
  case "$mode" in
    local|vps) ;;
    *) _log_err "Invalid --mode: $mode (expected local or vps)"; return 1 ;;
  esac
  case "$hash_source" in
    spot-hash|lan-asic|local-miner|vps) ;;
    *) _log_err "Invalid --hash-source: $hash_source"; return 1 ;;
  esac
  case "$pool_mode" in
    pool|solo) ;;
    *) _log_err "Invalid --pool-mode: $pool_mode (expected pool or solo)"; return 1 ;;
  esac
  case "$tunnel_mode" in
    auto|none|custom) ;;
    *) _log_err "Invalid --tunnel: $tunnel_mode (expected auto, none, or custom)"; return 1 ;;
  esac
  case "$runtime" in
    native|docker) ;;
    *) _log_err "Invalid --runtime: $runtime (expected native or docker)"; return 1 ;;
  esac
  if ! [[ "$pool_port" =~ ^[0-9]+$ ]] || [ "$pool_port" -lt 1 ] || [ "$pool_port" -gt 65535 ]; then
    _log_err "Invalid --pool-port: expected integer 1..65535."
    return 1
  fi
  if [ "$tunnel_mode" = "custom" ]; then
    _validate_tunnel_endpoint "$tunnel_endpoint" || return 1
  fi
  if [ "$pool_mode" = "pool" ] || [ -n "$pool_host" ]; then
    _validate_pool_host "$pool_host" || return 1
  fi
  _validate_dashboard_url "$dashboard_url" || return 1

  if [ "$enable_charity" = "true" ]; then
    if [ -z "$charity_address" ] || [[ "$charity_address" == REPLACE_WITH_* ]]; then
      _log_err "--enable-charity-split requires a valid --charity-address <bc1q...|bc1p...|1...|3...>."
      return 1
    fi
    arc_validate_address "$charity_address" "${addr_args[@]+"${addr_args[@]}"}" >/dev/null || {
      _log_err "Invalid --charity-address supplied."
      return 1
    }
  fi

  if [ "$interactive" = "true" ] && [ "$template_preset_set" != "true" ]; then
    printf '\nBlock template preset. Your node builds the block. DATUM sends that template to the pool.\n'
    printf '  1) Arc Standard (default) — Knots defaults and Arc block-weight limits\n'
    printf '  2) Core Default — Bitcoin Core relay defaults, still with Arc weight limits\n'
    printf '  3) Knots Filtered — stricter Knots data-carrier limits\n'
    printf '  4) Max Fees — permissive standard policy for leftover block space\n'
    printf '  5) Custom (advanced) — path to a preset JSON file\n'
    printf '  Choice [1]: '
    local preset_choice=""
    IFS= read -r preset_choice || preset_choice=""
    case "$preset_choice" in
      ""|1) template_preset="arc-standard" ;;
      2) template_preset="core-default" ;;
      3) template_preset="knots-filtered" ;;
      4) template_preset="max-fees" ;;
      5)
        template_preset="custom"
        printf '  Custom preset JSON path: '
        IFS= read -r template_config || template_config=""
        ;;
      *)
        _log_err "Unknown template preset choice."
        return 1
        ;;
    esac
  fi
  if [ -z "$template_preset" ]; then
    template_preset="$ARC_DEFAULT_TEMPLATE_PRESET"
  fi
  if [ -n "$SCRIPT_DIR" ] && [ -d "${SCRIPT_DIR}/config/template-presets" ]; then
    ARC_PRESET_DIR="${SCRIPT_DIR}/config/template-presets"
    export ARC_PRESET_DIR
  fi
  arc_preset_resolve "$template_preset" "$template_config" || return 1

  arc_vardiff_for_tier "$hash_tier" "$hash_source" || return 1
  arc_select_profile "$mode" "$prune_mb" || return 1
  arc_check_preflight "$dry_run" || return 1
  arc_validate_pool_pubkey "$pool_mode" "$pool_pubkey" "$dry_run" || return 1

  # Determine Stratum bind address per 3-tier reachability (DESIGN §5.6).
  local stratum_listen_addr="127.0.0.1"
  if [ "$mode" = "vps" ] || [ "$hash_source" = "lan-asic" ] || [ "$tunnel_mode" = "custom" ]; then
    stratum_listen_addr="0.0.0.0"
  fi

  # Resolve filesystem paths per mode (DESIGN §5.2).
  local bin_dir gateway_cfg_dir knots_dir logs_dir
  if [ "$mode" = "vps" ] && [ "$custom_config_dir" != "true" ]; then
    bin_dir="/usr/local/bin"
    gateway_cfg_dir="/etc/arcxbt"
    knots_dir="/var/lib/arcxbt/knots"
    logs_dir="/var/lib/arcxbt/logs"
  else
    bin_dir="${config_dir}/bin"
    gateway_cfg_dir="${config_dir}/config"
    knots_dir="${config_dir}/knots"
    logs_dir="${config_dir}/logs"
  fi

  if [ "$pool_mode" = "solo" ]; then
    pool_host=""
  fi

  local pair_code=""
  local status_token=""
  if [ "$no_telemetry" != "true" ]; then
    pair_code="$(arc_gen_pair_code)" || return 1
    if [ "$dry_run" != "true" ]; then
      status_token="$(arc_gen_status_token)" || return 1
    fi
  fi

  export ARC_MODE="$mode"
  export ARC_ADDRESS="$address"
  export ARC_ADDRESS_TYPE="$addr_type"
  export ARC_WORKER="$worker"
  export ARC_HASH_SOURCE="$hash_source"
  export ARC_HASH_TIER="$hash_tier"
  export ARC_POOL_MODE="$pool_mode"
  export ARC_POOL_HOST="$pool_host"
  export ARC_POOL_PORT="$pool_port"
  export ARC_POOL_PUBKEY="$pool_pubkey"
  export ARC_DASHBOARD_URL="$dashboard_url"
  export ARC_ENABLE_CHARITY_SPLIT="$enable_charity"
  export ARC_CHARITY_ADDRESS="$charity_address"
  export ARC_TUNNEL_MODE="$tunnel_mode"
  export ARC_TUNNEL_ENDPOINT="$tunnel_endpoint"
  export ARC_STRATUM_LISTEN_ADDR="$stratum_listen_addr"
  export ARC_STRATUM_LISTEN_PORT="23334"
  export ARC_RUNTIME="$runtime"
  export ARC_COOKIE_FILE="${knots_dir}/.cookie"
  export ARC_SUBMITBLOCKS_DIR="${logs_dir}/submitted_blocks"
  export ARC_GATEWAY_LOG_FILE="${logs_dir}/ratum-gateway.log"
  export ARC_NODE_PAIR_CODE="$pair_code"
  export ARC_NODE_STATUS_TOKEN="$status_token"
  export ARC_TELEMETRY_DISABLED="$no_telemetry"
  export ARC_NO_BROWSER="$no_browser"
  export ARC_NON_INTERACTIVE="$non_interactive"
  export ARC_INTERACTIVE="$interactive"

  if [ "$mode" = "vps" ] && [ "$(id -u)" -ne 0 ]; then
    if [ "$dry_run" = "true" ]; then
      _log_warn "--mode vps requires root privileges for live install (continuing because --dry-run is set)."
    else
      _log_err "--mode vps requires root privileges. Use --mode local for unprivileged installs."
      return 1
    fi
  fi

  local knots_line knots_url knots_file knots_sha
  local ratum_line ratum_url ratum_file ratum_sha
  knots_line="$(arc_knots_asset "$ARC_OS" "$ARC_ARCH")" || return 1
  ratum_line="$(arc_ratum_asset "$ARC_OS" "$ARC_ARCH")" || return 1
  read -r knots_url knots_file knots_sha <<EOF_KNOTS
$knots_line
EOF_KNOTS
  read -r ratum_url ratum_file ratum_sha <<EOF_RATUM
$ratum_line
EOF_RATUM

  if [ "$dry_run" = "true" ]; then
    arc_configure_tunnel "$tunnel_mode" "$tunnel_endpoint" "$config_dir" "$bin_dir" || return 1
    _log_info "Dry Run Plan (no files or directories will be created or modified)"
    printf '  Mode / Profile     : %s / %s\n' "$ARC_MODE" "$ARC_PROFILE_NAME"
    printf '  Knots Tuning       : prune=%sMB dbcache=%sMB par=%s maxmempool=%sMB txindex=%s\n' \
      "$ARC_PRUNE_MB" "$ARC_DBCACHE_MB" "$ARC_PAR" "$ARC_MAXMEMPOOL_MB" "$ARC_TXINDEX"
    printf '  Consensus Weights  : blockmaxweight=%s blockreservedweight=%s\n' \
      "$ARC_BLOCKMAXWEIGHT" "$ARC_BLOCKRESERVEDWEIGHT"
    printf '  Payout Address     : %s (%s)\n' "$ARC_ADDRESS" "$ARC_ADDRESS_TYPE"
    printf '  Worker / Hash      : %s · %s · tier=%s (vardiff_min=%s)\n' \
      "$ARC_WORKER" "$ARC_HASH_SOURCE" "$ARC_HASH_TIER" "$ARC_VARDIFF_MIN"
    printf '  Pool Target        : %s (%s:%s)\n' "$ARC_POOL_MODE" "${ARC_POOL_HOST:-none}" "$ARC_POOL_PORT"
    printf '  Charity Split      : %s\n' "$ARC_ENABLE_CHARITY_SPLIT"
    printf '  Reachability       : tunnel=%s · stratum=%s:%s\n' \
      "$ARC_TUNNEL_MODE" "$ARC_STRATUM_LISTEN_ADDR" "$ARC_STRATUM_LISTEN_PORT"
    printf '  Paired Telemetry   : %s%s\n' \
      "$([ "$no_telemetry" = "true" ] && printf 'disabled (--no-telemetry)' || printf 'enabled')" \
      "${pair_code:+ (code=${pair_code})}"
    printf '  Loopback APIs      : RPC 127.0.0.1:8332 · Admin 127.0.0.1:7152 · Miner 127.0.0.1:8000\n'
    printf '\n'
    _log_info "Pinned Verified Binaries (${ARC_OS}/${ARC_ARCH})"
    printf '  Bitcoin Knots      : %s\n' "$knots_file"
    printf '    SHA-256          : %s\n' "$knots_sha"
    printf '    fingerprint      : %s\n' "$(arc_short_fingerprint "$knots_sha")"
    printf '  ratum-gateway      : %s\n' "$ratum_file"
    printf '    SHA-256          : %s\n' "$ratum_sha"
    printf '    fingerprint      : %s\n' "$(arc_short_fingerprint "$ratum_sha")"
    printf '\n'
    _log_info "Planned Config Outputs (mode 0600, dirs 0700)"
    printf '  %s/bitcoin.conf\n' "$knots_dir"
    printf '  %s/datum_gateway_config.json\n' "$gateway_cfg_dir"
    printf '  %s/state.env\n' "$gateway_cfg_dir"
    _print_economics_and_card
    _log_ok "Dry run completed cleanly with zero filesystem mutations."
    return 0
  fi

  # Create private directories with strict permissions under umask 077 (zero sudo in --mode local).
  ( umask 077; mkdir -p "$config_dir" "$gateway_cfg_dir" "$knots_dir" "$logs_dir" "$ARC_SUBMITBLOCKS_DIR" ) || return 1
  chmod 0700 "$config_dir" "$gateway_cfg_dir" "$knots_dir" "$logs_dir" "$ARC_SUBMITBLOCKS_DIR" || return 1
  if [ "$bin_dir" = "${config_dir}/bin" ]; then
    ( umask 077; mkdir -p "$bin_dir" ) || return 1
  else
    mkdir -p "$bin_dir" || return 1
  fi

  if [ -n "$SCRIPT_DIR" ] && [ -r "${SCRIPT_DIR}/config/pools.json" ]; then
    local pools_tmp
    pools_tmp="$( umask 077; mktemp "${gateway_cfg_dir}/.tmp.XXXXXX" )" || return 1
    cp "${SCRIPT_DIR}/config/pools.json" "$pools_tmp" || { rm -f "$pools_tmp"; return 1; }
    chmod 0600 "$pools_tmp" || { rm -f "$pools_tmp"; return 1; }
    mv -f "$pools_tmp" "${gateway_cfg_dir}/pools.json" || { rm -f "$pools_tmp"; return 1; }
  elif type _arc_write_embedded_pools_json >/dev/null 2>&1; then
    _arc_write_embedded_pools_json "${gateway_cfg_dir}/pools.json" || return 1
  fi

  arc_configure_tunnel "$tunnel_mode" "$tunnel_endpoint" "$config_dir" "$bin_dir" || return 1
  if [ -n "$SCRIPT_DIR" ] && [ -d "${SCRIPT_DIR}/config/template-presets" ]; then
    ( umask 077; mkdir -p "${gateway_cfg_dir}/template-presets" ) || return 1
    cp "${SCRIPT_DIR}/config/template-presets/"*.json "${gateway_cfg_dir}/template-presets/" || return 1
    chmod 0600 "${gateway_cfg_dir}/template-presets/"*.json || return 1
  elif type _arc_write_embedded_presets >/dev/null 2>&1; then
    _arc_write_embedded_presets "${gateway_cfg_dir}/template-presets" || return 1
  fi
  if [ "$template_preset" = "custom" ]; then
    cp "$template_config" "${gateway_cfg_dir}/template-presets/custom.json" || return 1
    chmod 0600 "${gateway_cfg_dir}/template-presets/custom.json" || return 1
    ARC_TEMPLATE_PRESET_FILE="${gateway_cfg_dir}/template-presets/custom.json"
    export ARC_TEMPLATE_PRESET_FILE
  else
    ARC_PRESET_DIR="${gateway_cfg_dir}/template-presets"
    export ARC_PRESET_DIR
    arc_preset_resolve "$template_preset" "" || return 1
  fi

  arc_write_bitcoin_conf "${knots_dir}/bitcoin.conf" || return 1
  arc_write_gateway_config "${gateway_cfg_dir}/datum_gateway_config.json" || return 1
  arc_write_state_env "${gateway_cfg_dir}/state.env" || return 1
  _log_ok "Wrote 0600 configuration files under ${config_dir}"

  if [ "$runtime" = "docker" ]; then
    _log_warn "Docker runtime templates are planned for a later milestone; configs were written without launching containers."
  elif [ "$skip_download" = "1" ]; then
    _log_warn "Skipping binary downloads (--skip-download / ARC_SKIP_DOWNLOAD=1)."
  else
    _log_info "Downloading and verifying Bitcoin Knots ${ARC_KNOTS_VERSION} (${ARC_OS}/${ARC_ARCH})..."
    arc_download_and_verify "$knots_url" "$knots_file" "$knots_sha" "$bin_dir" bitcoind bitcoin-cli || return 1
    _log_ok "Installed verified bitcoind & bitcoin-cli in ${bin_dir}"

    if [ "$build_from_source" = "true" ]; then
      _log_info "Building ratum-gateway v${ARC_RATUM_VERSION} from source via Cargo..."
      _build_ratum_from_source "$bin_dir" || return 1
      _log_ok "Built and installed ratum-gateway in ${bin_dir}"
    else
      _log_info "Downloading and verifying ratum-gateway v${ARC_RATUM_VERSION} (${ARC_OS}/${ARC_ARCH})..."
      arc_download_and_verify "$ratum_url" "$ratum_file" "$ratum_sha" "$bin_dir" ratum-gateway || return 1
      _log_ok "Installed verified ratum-gateway in ${bin_dir}"
    fi
  fi

  # Install arc-node CLI and its shell libraries atomically.
  if { [ -n "$SCRIPT_DIR" ] && [ -r "${SCRIPT_DIR}/bin/arc-node" ]; } || type _arc_install_embedded_cli >/dev/null 2>&1; then
    local cli_tmp lib_install_dir lib_file lib_tmp lib_mode

    if [ "$mode" = "vps" ] && [ "$custom_config_dir" != "true" ]; then
      lib_install_dir="/usr/local/lib/arcxbt"
      lib_mode="0644"
      mkdir -p "$lib_install_dir" || return 1
      chmod 0755 "$lib_install_dir" || return 1
    else
      lib_install_dir="${config_dir}/lib"
      lib_mode="0600"
      ( umask 077; mkdir -p "$lib_install_dir" ) || return 1
      chmod 0700 "$lib_install_dir" || return 1
    fi

    if [ -n "$SCRIPT_DIR" ] && [ -r "${SCRIPT_DIR}/bin/arc-node" ]; then
      cli_tmp="$( umask 077; mktemp "${bin_dir}/.tmp.XXXXXX" )" || return 1
      cp "${SCRIPT_DIR}/bin/arc-node" "$cli_tmp" || { rm -f "$cli_tmp"; return 1; }
      chmod 0755 "$cli_tmp" || { rm -f "$cli_tmp"; return 1; }
      mv -f "$cli_tmp" "${bin_dir}/arc-node" || { rm -f "$cli_tmp"; return 1; }

      for lib_file in "${SCRIPT_DIR}/lib/"*.sh; do
        [ -r "$lib_file" ] || continue
        lib_tmp="$( umask 077; mktemp "${lib_install_dir}/.tmp.XXXXXX" )" || return 1
        cp "$lib_file" "$lib_tmp" || { rm -f "$lib_tmp"; return 1; }
        chmod "$lib_mode" "$lib_tmp" || { rm -f "$lib_tmp"; return 1; }
        mv -f "$lib_tmp" "${lib_install_dir}/$(basename "$lib_file")" || { rm -f "$lib_tmp"; return 1; }
      done
    else
      _arc_install_embedded_cli "$bin_dir" "$lib_install_dir" "$lib_mode" || return 1
    fi

    if [ "$mode" = "local" ] && [ "${ARC_SKIP_LOCAL_SYMLINK:-0}" != "1" ]; then
      if mkdir -p "${HOME}/.local/bin" 2>/dev/null; then
        ln -sf "${bin_dir}/arc-node" "${HOME}/.local/bin/arc-node" 2>/dev/null || true
      fi
    fi
    _log_ok "Installed arc-node CLI in ${bin_dir}/arc-node"
  fi

  _print_economics_and_card

  if [ "$no_launch" = "true" ] || [ "$runtime" = "docker" ]; then
    _log_ok "Installation complete (--no-launch set; services not started)."
    printf '\nManual launch commands:\n'
    printf '  %s/bitcoind -conf=%s/bitcoin.conf -datadir=%s\n' "$bin_dir" "$knots_dir" "$knots_dir"
    printf '  %s/ratum-gateway -c %s/datum_gateway_config.json\n\n' "$bin_dir" "$gateway_cfg_dir"
  else
    local enable_tunnel_svc="false"
    if [ "$tunnel_mode" = "auto" ] && [ -x "${bin_dir}/arc-tunnel" ]; then
      enable_tunnel_svc="true"
    fi
    arc_install_services "$mode" "$config_dir" "$enable_tunnel_svc" || return 1
    if [ "$mode" = "local" ] && [ "${ARC_SKIP_SHELL_PATH:-0}" != "1" ]; then
      arc_configure_shell_path "$bin_dir" || _log_warn "Could not update shell PATH rc files automatically."
    fi
    _log_ok "Supervised services installed and started."

    local stratum_ok="false"
    if [ "${ARC_SERVICE_NO_ACTIVATE:-0}" != "1" ]; then
      if arc_probe_stratum_local "127.0.0.1" "$ARC_STRATUM_LISTEN_PORT" 2 >/dev/null 2>&1; then
        stratum_ok="true"
      fi
      if [ "$tunnel_mode" = "custom" ] && [ -n "$tunnel_endpoint" ]; then
        local ext_host="${tunnel_endpoint%:*}"
        local ext_port="${tunnel_endpoint##*:}"
        if ! arc_probe_tcp_external "$ext_host" "$ext_port" "" 4 >/dev/null 2>&1; then
          _log_warn "External TCP probe to ${tunnel_endpoint} did not succeed yet; verify port forwarding before renting spot hash."
        fi
      fi
    fi

    if [ "$no_telemetry" != "true" ] && [ -n "$pair_code" ]; then
      ARC_STATUS_NODE_RUNNING="true" \
      ARC_STATUS_GW_RUNNING="true" \
      ARC_STATUS_STRATUM_READY="$stratum_ok" \
        arc_push_node_status "$ARC_DASHBOARD_URL" || true
      printf '\nPaired 4-Light Node Dashboard:\n  '
      arc_open_dashboard_url "$pair_code" "$ARC_DASHBOARD_URL" "false"
    fi

    printf '\nDay-2 management commands:\n'
    printf '  arc-node status\n'
    printf '  arc-node link --open\n'
    printf '  arc-node watch\n'
    printf '  arc-node verify --mode live\n'
    printf '  arc-node rental-card\n'
    printf '  arc-node logs gateway\n\n'
  fi
  return 0
}

main "$@"
