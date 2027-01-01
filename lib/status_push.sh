#!/usr/bin/env bash
# lib/status_push.sh — ADR-009 Paired Vercel Status Heartbeat & browser handoff.
# Outbound-only HTTPS status push using an ephemeral 0600 bearer token paired to
# a short human-readable code (ARC-XXXX). Strict zero-secret allowlist payload.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.
# Safe to source without side effects.

if [ "${_ARC_LIB_STATUS_PUSH_LOADED:-0}" = "1" ]; then
  return 0 2>/dev/null || true
fi
_ARC_LIB_STATUS_PUSH_LOADED=1

ARC_DEFAULT_DASHBOARD_URL="https://pool.arcxbt.com"
export ARC_DEFAULT_DASHBOARD_URL

# Pure-awk JSON string escaper (identical under Bash 3.2 / shopt -s compat32).
# Defined here if lib/config_gen.sh has not already been sourced.
if ! type _arc_json_escape >/dev/null 2>&1; then
  _arc_json_escape() {
    printf '%s\n' "${1:-}" | LC_ALL=C awk '
      BEGIN {
        ORS = ""
        for (i = 1; i < 32; i++) ctl[sprintf("%c", i)] = sprintf("\\u%04x", i)
        ctl["\\"] = "\\\\"
        ctl["\""] = "\\\""
        ctl["\r"] = "\\r"
        ctl["\t"] = "\\t"
        ctl["\b"] = "\\b"
        ctl["\f"] = "\\f"
      }
      {
        if (NR > 1) printf "%s", "\\n"
        n = length($0)
        out = ""
        for (i = 1; i <= n; i++) {
          c = substr($0, i, 1)
          if (c in ctl) out = out ctl[c]
          else out = out c
        }
        printf "%s", out
      }'
  }
fi

_arc_sp_bool() {
  case "${1:-false}" in
    true|1|yes) printf 'true' ;;
    *) printf 'false' ;;
  esac
}

_arc_sp_uint() {
  local v="${1:-0}"
  if [[ "$v" =~ ^[0-9]+$ ]]; then
    printf '%s' "$v"
  else
    printf '0'
  fi
}

_arc_sp_float() {
  local v="${1:-0}"
  local re_float='^[0-9]+(\.[0-9]+)?$'
  if [[ "$v" =~ $re_float ]]; then
    printf '%s' "$v"
  else
    printf '0'
  fi
}

# Returns 0 if host is private/loopback/local and must NEVER be sent in public_host.
_arc_sp_is_private_or_local_host() {
  local h="${1:-}"
  local low
  low="$(printf '%s' "$h" | tr '[:upper:]' '[:lower:]')"
  case "$low" in
    ""|localhost|localhost.|0.[0-9]*.[0-9]*.[0-9]*|127.*|::|"[::]"|::1|"[::1]"|::ffff:*|"[::ffff:"*|10.*|192.168.*|169.254.*|fc[0-9a-f][0-9a-f]:*|fd[0-9a-f][0-9a-f]:*|fe80:*|"[fc"*|"[fd"*|"[fe80:"*|*.local|"<"*)
      return 0
      ;;
    100.6[4-9].*|100.[7-9][0-9].*|100.1[0-1][0-9].*|100.12[0-7].*)
      return 0
      ;;
    172.1[6-9].*|172.2[0-9].*|172.3[0-1].*)
      return 0
      ;;
  esac
  # Reject anything resembling a filesystem path.
  case "$h" in
    */*|*\\*) return 0 ;;
  esac
  return 1
}

# Generate a human-friendly unambiguous pairing code:
# ^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$ (32-char alphabet, zero modulo bias).
# Uses openssl rand or /dev/urandom + od; never $RANDOM.
arc_gen_pair_code() {
  local raw_bytes=""
  if command -v openssl >/dev/null 2>&1 && command -v od >/dev/null 2>&1; then
    raw_bytes="$(openssl rand 4 2>/dev/null | od -An -tu1 2>/dev/null || true)"
  fi
  if [ -z "$raw_bytes" ] && [ -r /dev/urandom ] && command -v od >/dev/null 2>&1; then
    raw_bytes="$(dd if=/dev/urandom bs=4 count=1 2>/dev/null | od -An -tu1 2>/dev/null || true)"
  fi
  if [ -z "$raw_bytes" ]; then
    printf 'Error: unable to generate pair code (need openssl or /dev/urandom + od).\n' >&2
    return 1
  fi

  local code
  code="$(printf '%s\n' "$raw_bytes" | LC_ALL=C awk '
    BEGIN {
      alpha = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
      count = 0
      out = "ARC-"
    }
    {
      for (i = 1; i <= NF && count < 4; i++) {
        b = $i + 0
        idx = (b % 32) + 1
        out = out substr(alpha, idx, 1)
        count++
      }
    }
    END {
      if (count == 4) printf "%s", out
    }')"

  local re_pair='^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$'
  if ! [[ "$code" =~ $re_pair ]]; then
    printf 'Error: generated pair code failed format verification.\n' >&2
    return 1
  fi

  printf '%s\n' "$code"
  return 0
}

# Generate a 24-byte (48 lowercase hex) ephemeral bearer token for POST /api/node-status.
# Uses openssl rand or /dev/urandom + od; never $RANDOM.
arc_gen_status_token() {
  local tok=""
  if command -v openssl >/dev/null 2>&1; then
    tok="$(openssl rand -hex 24 2>/dev/null | tr -d ' \t\r\n' || true)"
  fi
  if [ -z "$tok" ] && [ -r /dev/urandom ] && command -v od >/dev/null 2>&1; then
    tok="$(dd if=/dev/urandom bs=24 count=1 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \t\r\n' || true)"
  fi
  tok="$(printf '%s' "$tok" | tr '[:upper:]' '[:lower:]')"
  if ! [[ "$tok" =~ ^[0-9a-f]{48}$ ]]; then
    printf 'Error: unable to generate 48-hex status token (need openssl or /dev/urandom + od).\n' >&2
    return 1
  fi
  printf '%s\n' "$tok"
  return 0
}

# Normalize supervised service state string to a strict allowlist.
_arc_sp_svc_state() {
  case "${1:-}" in
    running|stopped|disabled|unknown) printf '%s' "$1" ;;
    *) printf 'unknown' ;;
  esac
}

# Build strict allowlist JSON payload matching docs/DESIGN_AND_ARCHITECTURE.md §4.4 & §4.5 (ADR-010).
# Hard privacy boundary: NEVER includes .cookie, api.admin_password, bitcoin.conf,
# ARC_NODE_STATUS_TOKEN, local filesystem paths, wallet balances, private keys,
# or unconsented private/LAN IP addresses.
arc_build_status_payload() {
  local pair_code="${ARC_NODE_PAIR_CODE:-}"
  local miner_address="${ARC_ADDRESS:-}"
  local address_type="${ARC_ADDRESS_TYPE:-unknown}"
  local worker_name="${ARC_WORKER:-}"
  local allow_unpaired="${ARC_STATUS_ALLOW_UNPAIRED:-false}"
  local telemetry_disabled="${ARC_TELEMETRY_DISABLED:-false}"
  local telemetry_enabled="true"
  local pair_code_json="null"
  local node_running node_synced node_progress node_height node_tip_age_json node_mode knots_ver
  local gw_running gw_connected gw_serving_templates pool_mode pool_host pool_port ratum_ver
  local stratum_ready reachability pub_host pub_port hash_tier pw_hint
  local mining_handshake_json mining_last_job_json mining_accepted mining_rejected mining_hashrate mining_last_share_age_json
  local svc_knots svc_gateway svc_tunnel
  local error_code updated_at

  local re_pair='^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$'
  if [ "$telemetry_disabled" = "true" ] || [ "$telemetry_disabled" = "1" ]; then
    telemetry_enabled="false"
    pair_code_json="null"
  elif [[ "$pair_code" =~ $re_pair ]]; then
    telemetry_enabled="true"
    pair_code_json="$(printf '"%s"' "$(_arc_json_escape "$pair_code")")"
  elif [ "$allow_unpaired" = "true" ] && [ -z "$pair_code" ]; then
    telemetry_enabled="false"
    pair_code_json="null"
  else
    printf 'Status payload error: invalid or missing ARC_NODE_PAIR_CODE.\n' >&2
    return 1
  fi

  if [ -z "$miner_address" ]; then
    printf 'Status payload error: missing public ARC_ADDRESS.\n' >&2
    return 1
  fi

  case "$address_type" in
    p2wpkh|p2wsh|p2tr|p2pkh|p2sh|legacy-xbt|unknown) ;;
    *) address_type="unknown" ;;
  esac

  node_running="$(_arc_sp_bool "${ARC_STATUS_NODE_RUNNING:-false}")"
  node_synced="$(_arc_sp_bool "${ARC_STATUS_NODE_SYNCED:-false}")"
  node_progress="$(_arc_sp_float "${ARC_STATUS_NODE_PROGRESS_PCT:-0}")"
  node_height="$(_arc_sp_uint "${ARC_STATUS_NODE_TIP_HEIGHT:-0}")"
  node_tip_age_json="null"
  if [[ "${ARC_STATUS_NODE_TIP_AGE_SEC:-}" =~ ^[0-9]+$ ]]; then
    node_tip_age_json="${ARC_STATUS_NODE_TIP_AGE_SEC}"
  fi
  case "${ARC_MODE:-local}" in
    local|vps) node_mode="${ARC_MODE:-local}" ;;
    *) node_mode="local" ;;
  esac
  knots_ver="${ARC_KNOTS_VERSION:-29.4.3.knots20260508}"

  gw_running="$(_arc_sp_bool "${ARC_STATUS_GW_RUNNING:-false}")"
  gw_connected="$(_arc_sp_bool "${ARC_STATUS_GW_POOL_CONNECTED:-false}")"
  gw_serving_templates="$(_arc_sp_bool "${ARC_STATUS_GW_SERVING_TEMPLATES:-false}")"
  case "${ARC_POOL_MODE:-pool}" in
    pool|solo) pool_mode="${ARC_POOL_MODE:-pool}" ;;
    *) pool_mode="pool" ;;
  esac
  if [ "$pool_mode" = "solo" ]; then
    pool_host=""
  else
    pool_host="${ARC_STATUS_GW_POOL_HOST:-${ARC_POOL_HOST:-datum.arcxbt.com}}"
    if _arc_sp_is_private_or_local_host "$pool_host"; then
      pool_host=""
    fi
  fi
  pool_port="$(_arc_sp_uint "${ARC_POOL_PORT:-23335}")"
  local raw_pool_url="" pool_url_json="null"
  if [ "$pool_mode" != "solo" ]; then
    raw_pool_url="${ARC_STATUS_GW_POOL_URL:-${ARC_POOL_URL:-}}"
    if [ -n "$raw_pool_url" ] && [ "${#raw_pool_url}" -le 256 ]; then
      if printf '%s' "$raw_pool_url" | grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~:/?#\[\]@!$&'"'"'()*+,;=%-]*)?$'; then
        local url_host
        url_host="$(printf '%s' "$raw_pool_url" | sed -E 's|^https://([^/:]+).*|\1|')"
        if [ -n "$url_host" ] && ! _arc_sp_is_private_or_local_host "$url_host"; then
          pool_url_json="$(printf '"%s"' "$(_arc_json_escape "$raw_pool_url")")"
        fi
      fi
    fi
  fi
  ratum_ver="${ARC_RATUM_VERSION:-0.1.74}"

  stratum_ready="$(_arc_sp_bool "${ARC_STATUS_STRATUM_READY:-false}")"
  reachability="${ARC_STATUS_STRATUM_REACHABILITY:-}"
  if [ -z "$reachability" ]; then
    if [ "$node_mode" = "vps" ]; then
      reachability="vps"
    elif [ "${ARC_TUNNEL_MODE:-none}" = "auto" ] || [ "${ARC_TUNNEL_MODE:-none}" = "custom" ]; then
      reachability="tunnel"
    elif [ "${ARC_HASH_SOURCE:-}" = "lan-asic" ]; then
      reachability="lan"
    else
      reachability="local"
    fi
  fi
  case "$reachability" in
    tunnel|vps|lan|local) ;;
    *) reachability="local" ;;
  esac

  # Only expose public_host/public_port for consented public tunnel or VPS endpoints;
  # never leak loopback or RFC1918/CGNAT LAN IPs.
  pub_host="${ARC_STATUS_PUBLIC_HOST:-}"
  pub_port="${ARC_STATUS_PUBLIC_PORT:-}"
  if [ -z "$pub_host" ] && [ "${ARC_TUNNEL_MODE:-none}" = "custom" ] && [ -n "${ARC_TUNNEL_ENDPOINT:-}" ]; then
    pub_host="${ARC_TUNNEL_ENDPOINT%:*}"
    pub_port="${ARC_TUNNEL_ENDPOINT##*:}"
  fi

  local pub_host_json="null"
  local pub_port_json="null"
  if [ "$reachability" = "tunnel" ] || [ "$reachability" = "vps" ]; then
    if [ -n "$pub_host" ] && ! _arc_sp_is_private_or_local_host "$pub_host"; then
      pub_host_json="$(printf '"%s"' "$(_arc_json_escape "$pub_host")")"
      if [[ "$pub_port" =~ ^[0-9]+$ ]] && [ "$pub_port" -ge 1 ] && [ "$pub_port" -le 65535 ]; then
        pub_port_json="$pub_port"
      fi
    fi
  fi

  case "${ARC_HASH_TIER:-small}" in
    starter|small|medium|large) hash_tier="${ARC_HASH_TIER:-small}" ;;
    *) hash_tier="small" ;;
  esac
  pw_hint="${ARC_MRR_PASSWORD_HINT:-x}"

  # Read-only solo/local mining telemetry from ratum-gateway (strictly sanitized).
  local re_iso='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$'
  mining_handshake_json="null"
  if [ -n "${ARC_STATUS_MINING_HANDSHAKE_AT:-}" ] && printf '%s' "$ARC_STATUS_MINING_HANDSHAKE_AT" | grep -Eq "$re_iso"; then
    mining_handshake_json="$(printf '"%s"' "$(_arc_json_escape "$ARC_STATUS_MINING_HANDSHAKE_AT")")"
  fi
  mining_last_job_json="null"
  if [ -n "${ARC_STATUS_MINING_LAST_JOB_AT:-}" ] && printf '%s' "$ARC_STATUS_MINING_LAST_JOB_AT" | grep -Eq "$re_iso"; then
    mining_last_job_json="$(printf '"%s"' "$(_arc_json_escape "$ARC_STATUS_MINING_LAST_JOB_AT")")"
  fi
  mining_accepted="$(_arc_sp_uint "${ARC_STATUS_MINING_ACCEPTED_SHARES:-0}")"
  mining_rejected="$(_arc_sp_uint "${ARC_STATUS_MINING_REJECTED_SHARES:-0}")"
  mining_hashrate="$(_arc_sp_float "${ARC_STATUS_MINING_HASHRATE_THS:-0}")"
  mining_last_share_age_json="null"
  if [[ "${ARC_STATUS_MINING_LAST_SHARE_AGE_SEC:-}" =~ ^[0-9]+$ ]]; then
    mining_last_share_age_json="${ARC_STATUS_MINING_LAST_SHARE_AGE_SEC}"
  fi

  if [ -n "${ARC_STATUS_SVC_KNOTS:-}" ]; then
    svc_knots="$(_arc_sp_svc_state "$ARC_STATUS_SVC_KNOTS")"
  elif [ "$node_running" = "true" ]; then
    svc_knots="running"
  else
    svc_knots="stopped"
  fi

  if [ -n "${ARC_STATUS_SVC_GATEWAY:-}" ]; then
    svc_gateway="$(_arc_sp_svc_state "$ARC_STATUS_SVC_GATEWAY")"
  elif [ "$gw_running" = "true" ]; then
    svc_gateway="running"
  else
    svc_gateway="stopped"
  fi

  if [ -n "${ARC_STATUS_SVC_TUNNEL:-}" ]; then
    svc_tunnel="$(_arc_sp_svc_state "$ARC_STATUS_SVC_TUNNEL")"
  elif [ "${ARC_TUNNEL_MODE:-none}" = "none" ]; then
    svc_tunnel="disabled"
  else
    svc_tunnel="stopped"
  fi

  local error_json="null"
  error_code="${ARC_STATUS_ERROR_CODE:-}"
  if [ -n "$error_code" ] && [ "$error_code" != "null" ]; then
    local re_err='^[A-Za-z0-9._-]{1,64}$'
    if [[ "$error_code" =~ $re_err ]]; then
      error_json="$(printf '"%s"' "$(_arc_json_escape "$error_code")")"
    else
      error_json='"UNKNOWN_ERROR"'
    fi
  fi

  updated_at="${ARC_STATUS_UPDATED_AT:-}"
  if [ -z "$updated_at" ]; then
    updated_at="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  fi

  local esc_addr esc_worker esc_knots esc_pool_host esc_ratum esc_pw esc_updated
  esc_addr="$(_arc_json_escape "$miner_address")"
  esc_worker="$(_arc_json_escape "$worker_name")"
  esc_knots="$(_arc_json_escape "$knots_ver")"
  esc_pool_host="$(_arc_json_escape "$pool_host")"
  esc_ratum="$(_arc_json_escape "$ratum_ver")"
  esc_pw="$(_arc_json_escape "$pw_hint")"
  esc_updated="$(_arc_json_escape "$updated_at")"

  cat <<EOF_STATUS_JSON
{
  "schema_version": 1,
  "pair_code": ${pair_code_json},
  "telemetry_enabled": ${telemetry_enabled},
  "miner_address": "${esc_addr}",
  "address_type": "${address_type}",
  "worker_name": "${esc_worker}",
  "node": {
    "running": ${node_running},
    "synced": ${node_synced},
    "progress_pct": ${node_progress},
    "tip_height": ${node_height},
    "tip_age_sec": ${node_tip_age_json},
    "mode": "${node_mode}",
    "knots_version": "${esc_knots}"
  },
  "gateway": {
    "running": ${gw_running},
    "pool_connected": ${gw_connected},
    "serving_templates": ${gw_serving_templates},
    "pool_mode": "${pool_mode}",
    "pool_host": "${esc_pool_host}",
    "pool_port": ${pool_port},
    "pool_url": ${pool_url_json},
    "ratum_version": "${esc_ratum}"
  },
  "stratum": {
    "ready": ${stratum_ready},
    "reachability": "${reachability}",
    "public_host": ${pub_host_json},
    "public_port": ${pub_port_json},
    "hash_tier": "${hash_tier}",
    "password_hint": "${esc_pw}"
  },
  "mining": {
    "handshake_at": ${mining_handshake_json},
    "last_job_at": ${mining_last_job_json},
    "accepted_shares_total": ${mining_accepted},
    "rejected_stale_shares": ${mining_rejected},
    "hashrate_ths_realtime": ${mining_hashrate},
    "last_share_age_sec": ${mining_last_share_age_json}
  },
  "services": {
    "knots": "${svc_knots}",
    "gateway": "${svc_gateway}",
    "tunnel": "${svc_tunnel}"
  },
  "error_code": ${error_json},
  "updated_at": "${esc_updated}"
}
EOF_STATUS_JSON
  return 0
}

# Push allowlisted node status outbound over HTTPS to <dashboard_url>/api/node-status.
# Complete no-op (returns 0, zero network calls) when ARC_TELEMETRY_DISABLED=true or ARC_DRY_RUN=true.
# Non-fatal on offline/4xx/5xx errors; never prints ARC_NODE_STATUS_TOKEN.
# Usage: arc_push_node_status [dashboard_url] [prebuilt_payload]
arc_push_node_status() {
  local dashboard_url="${1:-${ARC_DASHBOARD_URL:-$ARC_DEFAULT_DASHBOARD_URL}}"
  local payload="${2:-}"
  local curl_bin="${ARC_TEST_CURL_BIN:-curl}"

  if [ "${ARC_TELEMETRY_DISABLED:-false}" = "true" ] || [ "${ARC_TELEMETRY_DISABLED:-0}" = "1" ]; then
    return 0
  fi
  if [ "${ARC_DRY_RUN:-false}" = "true" ]; then
    return 0
  fi

  local token="${ARC_NODE_STATUS_TOKEN:-}"
  if ! [[ "$token" =~ ^[0-9a-fA-F]{48}$ ]]; then
    return 0
  fi

  # Strip trailing slash from dashboard URL and enforce HTTPS strictly.
  dashboard_url="${dashboard_url%/}"
  case "$dashboard_url" in
    https://*) ;;
    *)
      printf 'Notice: skipping paired status heartbeat (dashboard URL must use https://).\n' >&2
      return 0
      ;;
  esac

  if ! command -v "$curl_bin" >/dev/null 2>&1; then
    return 0
  fi

  if [ -z "$payload" ]; then
    payload="$(arc_build_status_payload)" || return 0
  fi

  # Pass Authorization header via a 0600 temp curl config file in a subshell with
  # EXIT/INT/TERM cleanup so ARC_NODE_STATUS_TOKEN never appears in ps or lingers in /tmp.
  local rc=0
  (
    umask 077
    hdr_tmp="$(mktemp "${TMPDIR:-/tmp}/arcxbt-hdr.XXXXXX")" || exit 1
    trap 'rm -f "$hdr_tmp"' EXIT INT TERM
    chmod 0600 "$hdr_tmp" 2>/dev/null || true
    printf 'header = "Authorization: Bearer %s"\n' "$token" > "$hdr_tmp"
    printf '%s' "$payload" | "$curl_bin" \
      --proto '=https' \
      --proto-redir '=https' \
      -fsS \
      --connect-timeout 3 \
      --max-time 5 \
      -X POST \
      -H 'Content-Type: application/json' \
      -K "$hdr_tmp" \
      --data-binary @- \
      "${dashboard_url}/api/node-status" >/dev/null 2>&1
  ) || rc=$?

  if [ "$rc" -ne 0 ] && [ "${ARC_STATUS_PUSH_VERBOSE:-false}" = "true" ]; then
    printf 'Notice: paired status heartbeat skipped (offline or dashboard unavailable).\n' >&2
  fi
  return 0
}

# Print the paired Vercel 4-light GUI URL and optionally open it in the browser.
# Browser auto-open is strictly disabled under --dry-run, --non-interactive, --no-browser,
# or non-TTY sessions unless force_open=true (e.g. explicit `arc-node link --open`).
# Usage: arc_open_dashboard_url <pair_code> [dashboard_url] [force_open]
arc_open_dashboard_url() {
  local pair_code="${1:-${ARC_NODE_PAIR_CODE:-}}"
  local dashboard_url="${2:-${ARC_DASHBOARD_URL:-$ARC_DEFAULT_DASHBOARD_URL}}"
  local force_open="${3:-false}"
  local url
  local re_pair='^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$'
  local re_https='^https://[^[:space:][:cntrl:]]+$'

  if ! [[ "$pair_code" =~ $re_pair ]]; then
    printf 'Error: invalid pairing code for dashboard URL.\n' >&2
    return 1
  fi
  dashboard_url="${dashboard_url%/}"
  if ! [[ "$dashboard_url" =~ $re_https ]]; then
    printf 'Error: dashboard URL must be a valid https:// URL.\n' >&2
    return 1
  fi
  url="${dashboard_url}/my-node?code=${pair_code}"

  printf '%s\n' "$url"

  if [ "${ARC_DRY_RUN:-false}" = "true" ]; then
    return 0
  fi
  if [ "${ARC_NO_BROWSER:-false}" = "true" ]; then
    return 0
  fi
  if [ "$force_open" != "true" ]; then
    if [ "${ARC_NON_INTERACTIVE:-false}" = "true" ]; then
      return 0
    fi
    if [ "${ARC_INTERACTIVE:-false}" != "true" ] && { [ ! -t 0 ] || [ ! -t 1 ]; }; then
      return 0
    fi
  fi

  local opener="${ARC_TEST_BROWSER_CMD:-}"
  if [ -z "$opener" ]; then
    local os_s
    os_s="${ARC_TEST_UNAME_S:-$(uname -s 2>/dev/null || printf 'Unknown')}"
    case "$os_s" in
      Darwin|macos)
        if command -v open >/dev/null 2>&1; then
          opener="open"
        fi
        ;;
      *)
        if command -v xdg-open >/dev/null 2>&1; then
          opener="xdg-open"
        fi
        ;;
    esac
  fi

  if [ -n "$opener" ]; then
    "$opener" "$url" >/dev/null 2>&1 &
  fi
  return 0
}
