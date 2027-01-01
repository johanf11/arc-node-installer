#!/usr/bin/env bash
# lib/config_gen.sh — Generate 0600 bitcoin.conf, datum_gateway_config.json
# (iohzrd/ratum v0.1.74 gateway/src/config.rs), and state.env.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.
# Safe to source without side effects.

if [ "${_ARC_LIB_CONFIG_GEN_LOADED:-0}" = "1" ]; then
  return 0 2>/dev/null || true
fi
_ARC_LIB_CONFIG_GEN_LOADED=1

ARC_PLACEHOLDER_POOL_PUBKEY="REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY"
export ARC_PLACEHOLDER_POOL_PUBKEY

# Pure-awk JSON string escaper (identical under Bash 3.2 / shopt -s compat32,
# where ${s//\\/...} does not double backslashes). Escapes \, ", \r, \t, \n,
# \b, \f, and remaining 0x01-0x1f control bytes as \u00XX.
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

_arc_mkdir_private() {
  local d="${1:-}"
  [ -n "$d" ] || return 1
  ( umask 077; mkdir -p "$d" ) || return 1
  chmod 0700 "$d"
}

_arc_mktemp_in() {
  local d="${1:-}"
  [ -n "$d" ] || return 1
  ( umask 077; mktemp "${d}/.tmp.XXXXXX" )
}

_arc_resolve_curl_bin() {
  local c=""
  if [ -x /usr/bin/curl ]; then
    c="/usr/bin/curl"
  else
    c="$(command -v curl 2>/dev/null || true)"
    [ -n "$c" ] || c="/usr/bin/curl"
  fi
  case "$c" in
    *[[:cntrl:]]*)
      printf 'Config error: resolved curl path contains control characters; refusing to write blocknotify.\n' >&2
      return 1
      ;;
  esac
  printf '%s' "$c"
}

_arc_sh_quote() {
  local s="${1:-}"
  local esc
  esc="$(printf '%s' "$s" | sed "s/'/'\\\\''/g")"
  printf "'%s'" "$esc"
}

_arc_gen_admin_password() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 24 2>/dev/null && return 0
  fi
  if [ -r /dev/urandom ] && command -v od >/dev/null 2>&1; then
    dd if=/dev/urandom bs=24 count=1 2>/dev/null | od -An -tx1 | tr -d ' \t\r\n'
    printf '\n'
    return 0
  fi
  printf 'Error: unable to generate random admin_password (need openssl or /dev/urandom + od).\n' >&2
  return 1
}

arc_vardiff_for_tier() {
  local tier="${1:-small}"
  local hash_source="${2:-spot-hash}"

  case "$tier" in
    starter)
      if [ "$hash_source" = "local-miner" ]; then
        ARC_VARDIFF_MIN=512
      else
        ARC_VARDIFF_MIN=4096
      fi
      ARC_MRR_PASSWORD_HINT="x"
      ;;
    small)
      ARC_VARDIFF_MIN=65536
      ARC_MRR_PASSWORD_HINT="d=232830 (for ~100 TH/s MRR rigs; or x)"
      ;;
    medium)
      ARC_VARDIFF_MIN=262144
      ARC_MRR_PASSWORD_HINT="x (or rig-suggested d=...)"
      ;;
    large)
      ARC_VARDIFF_MIN=8388608
      ARC_MRR_PASSWORD_HINT="x"
      ;;
    *)
      printf 'Invalid hash tier: %s (expected starter, small, medium, or large)\n' "$tier" >&2
      return 1
      ;;
  esac

  export ARC_VARDIFF_MIN ARC_MRR_PASSWORD_HINT
  return 0
}

arc_validate_pool_pubkey() {
  local pool_mode="${1:-pool}"
  local pubkey="${2:-}"
  local dry_run="${3:-${ARC_DRY_RUN:-false}}"

  if [ "$pool_mode" = "solo" ]; then
    return 0
  fi

  case "$pubkey" in
    ""|REPLACE_WITH_*)
      if [ "$dry_run" = "true" ]; then
        printf 'Warning: Arc Mining Pool pubkey is still the staging placeholder in config/pools.json.\n' >&2
        printf 'Live pooled launch will fail until profiles.arc_primary.pool_pubkey is replaced with the 128-hex ratum-prime public key.\n' >&2
        return 0
      fi
      printf 'Refusing live pooled launch: Arc Mining Pool pubkey is still the staging placeholder.\n' >&2
      printf 'Edit config/pools.json and replace profiles.arc_primary.pool_pubkey with the 128-hex ratum-prime public key, then cut the next installer release.\n' >&2
      printf 'Until that release is published, pass --pool-pubkey <128-hex>, switch to --pool-mode solo, or run with --dry-run.\n' >&2
      return 1
      ;;
  esac

  if ! [[ "$pubkey" =~ ^[0-9a-fA-F]{128}$ ]]; then
    printf 'Invalid datum.pool_pubkey: expected exactly 128 hexadecimal characters.\n' >&2
    return 1
  fi

  return 0
}

arc_write_bitcoin_conf() {
  local output_path="${1:-}"
  local out_dir tmp_path curl_bin curl_q listen_val
  local prune_mb="${ARC_PRUNE_MB:-5500}"
  local dbcache_mb="${ARC_DBCACHE_MB:-256}"
  local par_val="${ARC_PAR:-2}"
  local maxmempool_mb="${ARC_MAXMEMPOOL_MB:-150}"
  local maxconnections_val="${ARC_MAXCONNECTIONS:-16}"
  local blockmaxweight="${ARC_BLOCKMAXWEIGHT:-785000}"
  local blockreservedweight="${ARC_BLOCKRESERVEDWEIGHT:-66000}"
  local txindex_val="${ARC_TXINDEX:-0}"
  local mode="${ARC_MODE:-local}"

  if [ -z "$output_path" ]; then
    printf 'Usage: arc_write_bitcoin_conf <output_path>\n' >&2
    return 1
  fi

  if [ "$prune_mb" -gt 0 ]; then
    txindex_val=0
  fi

  if [ "$mode" = "vps" ] && [ "$prune_mb" -eq 0 ]; then
    listen_val=1
  else
    listen_val=0
  fi

  out_dir="$(dirname "$output_path")"
  _arc_mkdir_private "$out_dir" || return 1

  curl_bin="$(_arc_resolve_curl_bin)" || return 1
  curl_q="$(_arc_sh_quote "$curl_bin")"
  tmp_path="$(_arc_mktemp_in "$out_dir")" || return 1

  (
    umask 077
    cat > "$tmp_path" <<EOF_BITCOIN_CONF
# Generated by arc-node-installer (https://github.com/buildquietly11/arc-node-installer)
# Node: Bitcoin Knots ${ARC_KNOTS_VERSION:-29.4.3.knots20260508} (XBT Blake2b)
# Consensus: RDTS 800,000 weight cap, 25,920-block (~180d) Coinbase Maturity Period from #979,919.

server=1
daemon=0
listen=${listen_val}
prune=${prune_mb}
dbcache=${dbcache_mb}
par=${par_val}
maxmempool=${maxmempool_mb}
maxconnections=${maxconnections_val}
EOF_BITCOIN_CONF

    if [ "$prune_mb" -eq 0 ] && [ "$txindex_val" -eq 1 ]; then
      printf 'txindex=1\n' >> "$tmp_path"
    fi

    cat >> "$tmp_path" <<EOF_BITCOIN_CONF_TAIL

# Reserve space for pooled DATUM coinbase outputs under RDTS limit
blockmaxweight=${blockmaxweight}
blockreservedweight=${blockreservedweight}
EOF_BITCOIN_CONF_TAIL

    if type arc_preset_emit_conf >/dev/null 2>&1 && [ -n "${ARC_TEMPLATE_PRESET_FILE:-}" ]; then
      arc_preset_emit_conf "${ARC_TEMPLATE_PRESET_FILE}" >> "$tmp_path" || return 1
    fi

    cat >> "$tmp_path" <<EOF_BITCOIN_CONF_RPC

# Strictly loopback-bound JSON-RPC authenticated via ephemeral .cookie
rpcbind=127.0.0.1
rpcallowip=127.0.0.1
rpcport=8332

# Instant block notification to local ratum-gateway API
blocknotify=${curl_q} -fsS --max-time 2 http://127.0.0.1:7152/NOTIFY >/dev/null 2>&1 || true
EOF_BITCOIN_CONF_RPC
  ) || {
    rm -f "$tmp_path"
    return 1
  }

  chmod 0600 "$tmp_path"
  mv -f "$tmp_path" "$output_path"
  return 0
}

arc_write_gateway_config() {
  local output_path="${1:-}"
  local out_dir tmp_path admin_pw
  local config_dir="${ARC_CONFIG_DIR:-${HOME}/.arcxbt}"
  local cookie_file="${ARC_COOKIE_FILE:-${config_dir}/knots/.cookie}"
  local submitblocks_dir="${ARC_SUBMITBLOCKS_DIR:-${config_dir}/logs/submitted_blocks}"
  local log_file="${ARC_GATEWAY_LOG_FILE:-${config_dir}/logs/ratum-gateway.log}"
  local stratum_listen_addr="${ARC_STRATUM_LISTEN_ADDR:-127.0.0.1}"
  local stratum_listen_port="${ARC_STRATUM_LISTEN_PORT:-23334}"
  local vardiff_min="${ARC_VARDIFF_MIN:-65536}"
  local pool_address="${ARC_ADDRESS:-}"
  local pool_mode="${ARC_POOL_MODE:-pool}"
  local pool_host="${ARC_POOL_HOST:-datum.arcxbt.com}"
  local pool_port="${ARC_POOL_PORT:-23335}"
  local pool_pubkey="${ARC_POOL_PUBKEY:-$ARC_PLACEHOLDER_POOL_PUBKEY}"
  local pool_url="${ARC_POOL_URL:-${ARC_DASHBOARD_URL:-https://pool.arcxbt.com}}"
  local pooled_mining_only="true"
  local enable_charity="${ARC_ENABLE_CHARITY_SPLIT:-false}"
  local charity_address="${ARC_CHARITY_ADDRESS:-}"
  local modifiers_json="{}"

  if [ -z "$output_path" ]; then
    printf 'Usage: arc_write_gateway_config <output_path>\n' >&2
    return 1
  fi
  if [ -z "$pool_address" ]; then
    printf 'Config error: ARC_ADDRESS is required to write datum_gateway_config.json\n' >&2
    return 1
  fi

  arc_validate_pool_pubkey "$pool_mode" "$pool_pubkey" "${ARC_DRY_RUN:-false}" || return 1

  if [ "$pool_mode" = "solo" ]; then
    pool_host=""
    pool_pubkey=""
    pool_url=""
    pooled_mining_only="false"
  fi

  if [ "$enable_charity" = "true" ]; then
    if [ -z "$charity_address" ]; then
      printf 'Config error: ARC_CHARITY_ADDRESS is required when charity split is enabled.\n' >&2
      return 1
    fi
    # Include "" => 0.995 so ratum-gateway credits the miner for the remaining 99.5%
    # and reports zero uncovered share error on startup (username.rs).
    modifiers_json="$(printf '{\n      "charity": {\n        "%s": 0.005,\n        "": 0.995\n      }\n    }' "$(_arc_json_escape "$charity_address")")"
  fi

  if [ -n "${ARC_PRESERVE_ADMIN_PASSWORD:-}" ] && [[ "${ARC_PRESERVE_ADMIN_PASSWORD}" =~ ^[0-9a-fA-F]{48}$ ]]; then
    admin_pw="$ARC_PRESERVE_ADMIN_PASSWORD"
  else
    admin_pw="$(_arc_gen_admin_password)" || return 1
    if ! [[ "$admin_pw" =~ ^[0-9a-f]{48}$ ]]; then
      printf 'Internal error: generated api.admin_password is not 48 lowercase hex characters.\n' >&2
      return 1
    fi
  fi

  out_dir="$(dirname "$output_path")"
  _arc_mkdir_private "$out_dir" || return 1
  tmp_path="$(_arc_mktemp_in "$out_dir")" || return 1

  local coinbase_secondary="ArcXBT"
  if [ -n "${ARC_WORKER:-}" ]; then
    local clean_tag
    clean_tag="$(printf '%s' "$ARC_WORKER" | tr -cd 'A-Za-z0-9._-' | cut -c1-24)"
    if [ -n "$clean_tag" ]; then
      coinbase_secondary="ArcXBT/${clean_tag}"
    fi
  fi

  local esc_cookie esc_pool_addr esc_submit_dir esc_pool_host esc_pool_pubkey esc_pool_url esc_stratum_addr esc_log_file esc_admin_pw esc_cb_secondary
  esc_cookie="$(_arc_json_escape "$cookie_file")"
  esc_pool_addr="$(_arc_json_escape "$pool_address")"
  esc_submit_dir="$(_arc_json_escape "$submitblocks_dir")"
  esc_pool_host="$(_arc_json_escape "$pool_host")"
  esc_pool_pubkey="$(_arc_json_escape "$pool_pubkey")"
  esc_pool_url="$(_arc_json_escape "$pool_url")"
  esc_stratum_addr="$(_arc_json_escape "$stratum_listen_addr")"
  esc_log_file="$(_arc_json_escape "$log_file")"
  esc_admin_pw="$(_arc_json_escape "$admin_pw")"
  esc_cb_secondary="$(_arc_json_escape "$coinbase_secondary")"

  (
    umask 077
    cat > "$tmp_path" <<EOF_GATEWAY_JSON
{
  "bitcoind": {
    "rpcurl": "http://127.0.0.1:8332",
    "rpccookiefile": "${esc_cookie}",
    "work_update_seconds": 40,
    "notify_fallback": true
  },
  "stratum": {
    "listen_addr": "${esc_stratum_addr}",
    "listen_port": ${stratum_listen_port},
    "max_clients": 128,
    "max_clients_per_thread": 64,
    "max_threads": 2,
    "vardiff_min": ${vardiff_min},
    "vardiff_target_shares_min": 3,
    "vardiff_quickdiff_count": 8,
    "vardiff_quickdiff_delta": 8,
    "share_stale_seconds": 120,
    "require_address_username": true,
    "username_modifiers": ${modifiers_json}
  },
  "mining": {
    "pool_address": "${esc_pool_addr}",
    "coinbase_tag_primary": "",
    "coinbase_tag_secondary": "${esc_cb_secondary}",
    "coinbase_unique_id": 4242,
    "save_submitblocks_dir": "${esc_submit_dir}"
  },
  "datum": {
    "pool_host": "${esc_pool_host}",
    "pool_port": ${pool_port},
    "pool_pubkey": "${esc_pool_pubkey}",
    "pool_url": "${esc_pool_url}",
    "fallback_pools": [],
    "pool_pass_workers": true,
    "pool_pass_full_users": true,
    "pooled_mining_only": ${pooled_mining_only},
    "protocol_v3": true,
    "protocol_global_timeout": 60
  },
  "api": {
    "listen_addr": "127.0.0.1",
    "listen_port": 7152,
    "miner_listen_addr": "127.0.0.1",
    "miner_listen_port": 8000,
    "admin_password": "${esc_admin_pw}",
    "modify_conf": false
  },
  "logger": {
    "log_to_console": true,
    "log_to_stderr": false,
    "log_to_file": true,
    "log_file": "${esc_log_file}",
    "log_rotate_daily": true,
    "log_calling_function": true,
    "log_level_console": 2,
    "log_level_file": 2
  }
}
EOF_GATEWAY_JSON
  ) || {
    rm -f "$tmp_path"
    return 1
  }

  if command -v jq >/dev/null 2>&1; then
    if ! jq empty "$tmp_path" >/dev/null 2>&1; then
      printf 'Internal error: generated datum_gateway_config.json failed JSON validation.\n' >&2
      rm -f "$tmp_path"
      return 1
    fi
  fi

  chmod 0600 "$tmp_path"
  mv -f "$tmp_path" "$output_path"
  return 0
}

arc_write_state_env() {
  local output_path="${1:-}"
  local out_dir tmp_path

  if [ -z "$output_path" ]; then
    printf 'Usage: arc_write_state_env <output_path>\n' >&2
    return 1
  fi

  out_dir="$(dirname "$output_path")"
  _arc_mkdir_private "$out_dir" || return 1
  tmp_path="$(_arc_mktemp_in "$out_dir")" || return 1

  (
    umask 077
    {
      printf '# Generated by arc-node-installer (do not store private keys here)\n'
      printf 'ARC_MODE=%s\n' "$(_arc_sh_quote "${ARC_MODE:-local}")"
      printf 'ARC_CONFIG_DIR=%s\n' "$(_arc_sh_quote "${ARC_CONFIG_DIR:-}")"
      printf 'ARC_ADDRESS=%s\n' "$(_arc_sh_quote "${ARC_ADDRESS:-}")"
      printf 'ARC_ADDRESS_TYPE=%s\n' "$(_arc_sh_quote "${ARC_ADDRESS_TYPE:-}")"
      printf 'ARC_WORKER=%s\n' "$(_arc_sh_quote "${ARC_WORKER:-}")"
      printf 'ARC_HASH_SOURCE=%s\n' "$(_arc_sh_quote "${ARC_HASH_SOURCE:-spot-hash}")"
      printf 'ARC_HASH_TIER=%s\n' "$(_arc_sh_quote "${ARC_HASH_TIER:-small}")"
      printf 'ARC_VARDIFF_MIN=%s\n' "$(_arc_sh_quote "${ARC_VARDIFF_MIN:-65536}")"
      printf 'ARC_MRR_PASSWORD_HINT=%s\n' "$(_arc_sh_quote "${ARC_MRR_PASSWORD_HINT:-x}")"
      printf 'ARC_POOL_MODE=%s\n' "$(_arc_sh_quote "${ARC_POOL_MODE:-pool}")"
      printf 'ARC_POOL_HOST=%s\n' "$(_arc_sh_quote "${ARC_POOL_HOST-}")"
      printf 'ARC_POOL_PORT=%s\n' "$(_arc_sh_quote "${ARC_POOL_PORT:-23335}")"
      printf 'ARC_POOL_URL=%s\n' "$(_arc_sh_quote "${ARC_POOL_URL-}")"
      printf 'ARC_DASHBOARD_URL=%s\n' "$(_arc_sh_quote "${ARC_DASHBOARD_URL:-https://pool.arcxbt.com}")"
      printf 'ARC_ENABLE_CHARITY_SPLIT=%s\n' "$(_arc_sh_quote "${ARC_ENABLE_CHARITY_SPLIT:-false}")"
      printf 'ARC_CHARITY_ADDRESS=%s\n' "$(_arc_sh_quote "${ARC_CHARITY_ADDRESS:-}")"
      printf 'ARC_TUNNEL_MODE=%s\n' "$(_arc_sh_quote "${ARC_TUNNEL_MODE:-auto}")"
      printf 'ARC_TUNNEL_ENDPOINT=%s\n' "$(_arc_sh_quote "${ARC_TUNNEL_ENDPOINT:-}")"
      printf 'ARC_STRATUM_LISTEN_ADDR=%s\n' "$(_arc_sh_quote "${ARC_STRATUM_LISTEN_ADDR:-127.0.0.1}")"
      printf 'ARC_STRATUM_LISTEN_PORT=%s\n' "$(_arc_sh_quote "${ARC_STRATUM_LISTEN_PORT:-23334}")"
      printf 'ARC_RUNTIME=%s\n' "$(_arc_sh_quote "${ARC_RUNTIME:-native}")"
      printf 'ARC_KNOTS_VERSION=%s\n' "$(_arc_sh_quote "${ARC_KNOTS_VERSION:-29.4.3.knots20260508}")"
      printf 'ARC_RATUM_VERSION=%s\n' "$(_arc_sh_quote "${ARC_RATUM_VERSION:-0.1.74}")"
      printf 'ARC_PROFILE_NAME=%s\n' "$(_arc_sh_quote "${ARC_PROFILE_NAME:-}")"
      printf 'ARC_PRUNE_MB=%s\n' "$(_arc_sh_quote "${ARC_PRUNE_MB:-5500}")"
      printf 'ARC_NODE_PAIR_CODE=%s\n' "$(_arc_sh_quote "${ARC_NODE_PAIR_CODE:-}")"
      printf 'ARC_NODE_STATUS_TOKEN=%s\n' "$(_arc_sh_quote "${ARC_NODE_STATUS_TOKEN:-}")"
      printf 'ARC_TELEMETRY_DISABLED=%s\n' "$(_arc_sh_quote "${ARC_TELEMETRY_DISABLED:-false}")"
      printf 'ARC_TEMPLATE_PRESET=%s\n' "$(_arc_sh_quote "${ARC_TEMPLATE_PRESET:-arc-standard}")"
      printf 'ARC_TEMPLATE_PRESET_NAME=%s\n' "$(_arc_sh_quote "${ARC_TEMPLATE_PRESET_NAME:-Arc Standard}")"
      printf 'ARC_TEMPLATE_PRESET_FILE=%s\n' "$(_arc_sh_quote "${ARC_TEMPLATE_PRESET_FILE:-}")"
    } > "$tmp_path"
  ) || {
    rm -f "$tmp_path"
    return 1
  }

  chmod 0600 "$tmp_path"
  mv -f "$tmp_path" "$output_path"
  return 0
}

_arc_pools_json_path() {
  if [ -n "${ARC_CLI_POOLS_JSON:-}" ] && [ -r "${ARC_CLI_POOLS_JSON}" ]; then
    printf '%s' "$ARC_CLI_POOLS_JSON"
    return 0
  fi
  if [ -n "${ARC_CONFIG_DIR:-}" ] && [ -r "${ARC_CONFIG_DIR}/config/pools.json" ]; then
    printf '%s' "${ARC_CONFIG_DIR}/config/pools.json"
    return 0
  fi
  if [ -n "${SCRIPT_DIR:-}" ] && [ -r "${SCRIPT_DIR}/config/pools.json" ]; then
    printf '%s' "${SCRIPT_DIR}/config/pools.json"
    return 0
  fi
  return 1
}

_arc_pools_arc_primary_field() {
  local key="$1"
  local pools_file=""
  if pools_file="$(_arc_pools_json_path)"; then
    awk -v key="$key" '
      /"arc_primary"/ { in_arc=1 }
      in_arc && $0 ~ "\"" key "\"" {
        line=$0
        sub(/^[^:]*:[[:space:]]*/, "", line)
        gsub(/[",[:space:]]/, "", line)
        print line
        exit
      }
    ' "$pools_file"
    return 0
  fi
  if type _arc_read_embedded_pools_field >/dev/null 2>&1; then
    _arc_read_embedded_pools_field "$key"
    return $?
  fi
  return 1
}

_arc_utc_today() {
  if [ -n "${ARC_TEST_UTC_TODAY:-}" ]; then
    printf '%s' "$ARC_TEST_UTC_TODAY"
    return 0
  fi
  date -u +%Y-%m-%d
}

_arc_add_days() {
  local start="$1"
  local days="$2"
  if date -u -d "${start} + ${days} days" +%Y-%m-%d >/dev/null 2>&1; then
    date -u -d "${start} + ${days} days" +%Y-%m-%d
  else
    date -u -j -v+"${days}"d -f "%Y-%m-%d" "$start" +%Y-%m-%d
  fi
}

_arc_launch_month_active() {
  local launch_date="$1"
  local days="$2"
  local ends=""
  if [ -z "$launch_date" ] || [ "$launch_date" = "null" ]; then
    return 0
  fi
  ends="$(_arc_add_days "$launch_date" "$days")" || return 0
  [ "$(_arc_utc_today)" \< "$ends" ]
}

# Human fee phrase for DATUM pool summaries. Reads the schedule in config/pools.json.
arc_datum_fee_phrase() {
  local pool_mode="${1:-pool}"
  local launch_date days datum_launch datum_standard stratum_launch stratum_standard
  if [ "$pool_mode" = "solo" ]; then
    printf '%s' "0.00% pool fee in solo mode"
    return 0
  fi
  launch_date="$(_arc_pools_arc_primary_field launch_date 2>/dev/null || true)"
  days="$(_arc_pools_arc_primary_field launch_month_days 2>/dev/null || true)"
  datum_launch="$(_arc_pools_arc_primary_field datum_launch_fee_bps 2>/dev/null || true)"
  datum_standard="$(_arc_pools_arc_primary_field datum_standard_fee_bps 2>/dev/null || true)"
  stratum_launch="$(_arc_pools_arc_primary_field stratum_launch_fee_bps 2>/dev/null || true)"
  stratum_standard="$(_arc_pools_arc_primary_field stratum_standard_fee_bps 2>/dev/null || true)"
  [ -n "$days" ] || days="30"
  [ -n "$datum_launch" ] || datum_launch="0"
  [ -n "$datum_standard" ] || datum_standard="100"
  [ -n "$stratum_launch" ] || stratum_launch="100"
  [ -n "$stratum_standard" ] || stratum_standard="150"
  if _arc_launch_month_active "$launch_date" "$days"; then
    if [ -n "$launch_date" ] && [ "$launch_date" != "null" ]; then
      printf 'Launch month: %s.%02d%% DATUM (from %s, %s days) · after launch month %s.%02d%% DATUM · hosted Stratum %s.%02d%% now, %s.%02d%% after' \
        "$((datum_launch / 100))" "$((datum_launch % 100))" "$launch_date" "$days" \
        "$((datum_standard / 100))" "$((datum_standard % 100))" \
        "$((stratum_launch / 100))" "$((stratum_launch % 100))" \
        "$((stratum_standard / 100))" "$((stratum_standard % 100))"
    else
      printf 'Launch month: %s.%02d%% DATUM (%s days from LAUNCH_DATE; date not set) · after launch month %s.%02d%% DATUM · hosted Stratum %s.%02d%% now, %s.%02d%% after' \
        "$((datum_launch / 100))" "$((datum_launch % 100))" "$days" \
        "$((datum_standard / 100))" "$((datum_standard % 100))" \
        "$((stratum_launch / 100))" "$((stratum_launch % 100))" \
        "$((stratum_standard / 100))" "$((stratum_standard % 100))"
    fi
    return 0
  fi
  printf '%s.%02d%% DATUM pool fee · hosted Stratum %s.%02d%%' \
    "$((datum_standard / 100))" "$((datum_standard % 100))" \
    "$((stratum_standard / 100))" "$((stratum_standard % 100))"
}

# Backup pool for DATUM miners. Empty in solo mode.
arc_failover_summary() {
  local pool_mode="${1:-pool}"
  local worker="${2:-}"
  if [ "$pool_mode" = "solo" ]; then
    return 0
  fi
  printf '  FAILOVER BACKUP POOL:\n'
  printf '    stratum+tcp://stratum.arcxbt.com:23334\n'
  printf '    Username: %s\n' "$worker"
  printf '    Failover only — skips DATUM, Arc builds the block, billed at the Stratum rate.\n'
}
