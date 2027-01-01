#!/usr/bin/env bash
# tests/verify_config.sh — Verify config templates, generated 0600 configs,
# pubkey placeholder guard, and Bash 3.2 / terminology static guardrails.

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)"

# shellcheck source=lib/address.sh
. "${REPO_ROOT}/lib/address.sh"
# shellcheck source=lib/hardware.sh
. "${REPO_ROOT}/lib/hardware.sh"
# shellcheck source=lib/checksums.sh
. "${REPO_ROOT}/lib/checksums.sh"
# shellcheck source=lib/config_gen.sh
. "${REPO_ROOT}/lib/config_gen.sh"
# shellcheck source=lib/presets.sh
. "${REPO_ROOT}/lib/presets.sh"

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-verify.XXXXXX")"
trap 'rm -rf "$TMP_ROOT"' EXIT INT TERM

FAILURES=0

pass() {
  printf '[PASS] %s\n' "$1"
}

fail() {
  printf '[FAIL] %s\n' "$1" >&2
  FAILURES=$(( FAILURES + 1 ))
}

file_mode() {
  stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"
}

assert_eq() {
  local label="$1" actual="$2" expected="$3"
  if [ "$actual" = "$expected" ]; then
    pass "$label"
  else
    fail "$label (expected '$expected', got '$actual')"
  fi
}

assert_contains() {
  local label="$1" file="$2" needle="$3"
  if grep -Fq "$needle" "$file"; then
    pass "$label"
  else
    fail "$label (missing '$needle' in $file)"
  fi
}

assert_not_contains() {
  local label="$1" file="$2" needle="$3"
  if grep -Fq "$needle" "$file"; then
    fail "$label (unexpected '$needle' in $file)"
  else
    pass "$label"
  fi
}

command -v jq >/dev/null 2>&1 || {
  printf '[FAIL] jq is required to run tests/verify_config.sh\n' >&2
  exit 1
}

# --- Static template checks ---
jq -e '
  .network.pow_algorithm == "blake2b-256" and
  .network.block_max_weight == 785000 and
  .network.block_reserved_weight == 66000 and
  .network.coinbase_maturity_blocks == 25920 and
  .profiles.arc_primary.pool_host == "datum.arcxbt.com" and
  .profiles.arc_primary.pool_port == 23335 and
  .profiles.arc_primary.pool_url == "https://pool.arcxbt.com" and
  .profiles.arc_primary.pool_pubkey_status == "live" and
  (.profiles.arc_primary.pool_pubkey | test("^[0-9a-fA-F]{128}$")) and
  .profiles.arc_primary.fee_bps == 0 and
  .profiles.arc_primary.launch_date == "2027-01-01" and
  .profiles.arc_primary.launch_month_days == 30 and
  .profiles.arc_primary.datum_launch_fee_bps == 0 and
  .profiles.arc_primary.datum_standard_fee_bps == 100 and
  .profiles.arc_primary.stratum_launch_fee_bps == 100 and
  .profiles.arc_primary.stratum_standard_fee_bps == 150 and
  .profiles.arc_primary.optional_charity_split.enabled_by_default == false
' "${REPO_ROOT}/config/pools.json" >/dev/null \
  && pass "config/pools.json invariants valid" \
  || fail "config/pools.json invariants failed"

jq -e '
  .bitcoind.rpcurl == "http://127.0.0.1:8332" and
  .stratum.require_address_username == true and
  .api.listen_addr == "127.0.0.1" and
  .api.listen_port == 7152 and
  .api.miner_listen_addr == "127.0.0.1" and
  .api.miner_listen_port == 8000 and
  .datum.protocol_v3 == true
' "${REPO_ROOT}/config/datum_gateway_config.example.json" >/dev/null \
  && pass "config/datum_gateway_config.example.json invariants valid" \
  || fail "config/datum_gateway_config.example.json invariants failed"

# --- Scenario A: Apple Silicon M4 macOS arm64 pruned laptop (pooled) ---
TEST_PUBKEY="$(awk 'BEGIN{for(i=0;i<128;i++) printf "a"}')"
ADDR_MAIN="bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
ADDR_CHARITY="bc1p5cyxnuxmeuwuvkwfem96lqzszd02n6xdcjrs20cac6yqjjwudpxqkedrcr"

A_DIR="${TMP_ROOT}/scenario-a"
(
  export ARC_TEST_UNAME_S="Darwin"
  export ARC_TEST_UNAME_M="arm64"
  export ARC_TEST_DISTRO="macOS 15.2"
  export ARC_TEST_CPU_BRAND="Apple M4"
  export ARC_TEST_CORES="10"
  export ARC_TEST_RAM_MB="16384"
  export ARC_TEST_DISK_FREE_GB="80"
  export ARC_TEST_HAS_BATTERY="true"
  export ARC_CONFIG_DIR="$A_DIR"
  export ARC_MODE="local"
  export ARC_DRY_RUN="false"
  export ARC_ADDRESS="$ADDR_MAIN"
  export ARC_ADDRESS_TYPE="p2wpkh"
  export ARC_WORKER="m4-macbook"
  export ARC_HASH_SOURCE="spot-hash"
  export ARC_HASH_TIER="small"
  export ARC_POOL_MODE="pool"
  export ARC_POOL_HOST="datum.arcxbt.com"
  export ARC_POOL_PORT="23335"
  export ARC_POOL_PUBKEY="$TEST_PUBKEY"
  export ARC_DASHBOARD_URL="https://pool.arcxbt.com"
  export ARC_ENABLE_CHARITY_SPLIT="false"
  export ARC_CHARITY_ADDRESS=""
  export ARC_STRATUM_LISTEN_ADDR="127.0.0.1"
  export ARC_STRATUM_LISTEN_PORT="23334"
  export ARC_COOKIE_FILE="${A_DIR}/knots/.cookie"
  export ARC_SUBMITBLOCKS_DIR="${A_DIR}/logs/submitted_blocks"
  export ARC_GATEWAY_LOG_FILE="${A_DIR}/logs/ratum-gateway.log"

  arc_detect_platform
  arc_select_profile "local" ""
  arc_vardiff_for_tier "small" "spot-hash"
  arc_write_bitcoin_conf "${A_DIR}/knots/bitcoin.conf"
  arc_write_gateway_config "${A_DIR}/config/datum_gateway_config.json"
  arc_write_state_env "${A_DIR}/config/state.env"
)

assert_eq "Scenario A bitcoin.conf mode 0600" "$(file_mode "${A_DIR}/knots/bitcoin.conf")" "600"
assert_eq "Scenario A datum_gateway_config.json mode 0600" "$(file_mode "${A_DIR}/config/datum_gateway_config.json")" "600"
assert_eq "Scenario A state.env mode 0600" "$(file_mode "${A_DIR}/config/state.env")" "600"
assert_contains "Scenario A blockmaxweight=785000" "${A_DIR}/knots/bitcoin.conf" "blockmaxweight=785000"
assert_contains "Scenario A blockreservedweight=66000" "${A_DIR}/knots/bitcoin.conf" "blockreservedweight=66000"
assert_contains "Scenario A rpcbind=127.0.0.1" "${A_DIR}/knots/bitcoin.conf" "rpcbind=127.0.0.1"
assert_contains "Scenario A rpcallowip=127.0.0.1" "${A_DIR}/knots/bitcoin.conf" "rpcallowip=127.0.0.1"
assert_contains "Scenario A rpcport=8332" "${A_DIR}/knots/bitcoin.conf" "rpcport=8332"
assert_contains "Scenario A prune=5500" "${A_DIR}/knots/bitcoin.conf" "prune=5500"
assert_not_contains "Scenario A no txindex when pruned" "${A_DIR}/knots/bitcoin.conf" "txindex=1"

jq -e --arg pk "$TEST_PUBKEY" --arg addr "$ADDR_MAIN" '
  .bitcoind.rpcurl == "http://127.0.0.1:8332" and
  .stratum.listen_addr == "127.0.0.1" and
  .stratum.listen_port == 23334 and
  .stratum.vardiff_min == 65536 and
  .stratum.require_address_username == true and
  (.stratum.username_modifiers | length) == 0 and
  .mining.pool_address == $addr and
  .datum.pool_host == "datum.arcxbt.com" and
  .datum.pool_port == 23335 and
  .datum.pool_pubkey == $pk and
  .datum.pooled_mining_only == true and
  .datum.protocol_v3 == true and
  .api.listen_addr == "127.0.0.1" and
  .api.listen_port == 7152 and
  .api.miner_listen_addr == "127.0.0.1" and
  .api.miner_listen_port == 8000 and
  (.api.admin_password | test("^[0-9a-fA-F]{48}$")) and
  .api.modify_conf == false and
  .logger.log_to_file == true
' "${A_DIR}/config/datum_gateway_config.json" >/dev/null \
  && pass "Scenario A datum_gateway_config.json schema verified" \
  || fail "Scenario A datum_gateway_config.json schema failed"

# --- Scenario B: Solo mode + zero-fork 0.5% ~charity modifier ---
B_DIR="${TMP_ROOT}/scenario-b"
(
  export ARC_TEST_UNAME_S="Linux"
  export ARC_TEST_UNAME_M="x86_64"
  export ARC_TEST_RAM_MB="8192"
  export ARC_TEST_DISK_FREE_GB="50"
  export ARC_TEST_HAS_BATTERY="true"
  export ARC_CONFIG_DIR="$B_DIR"
  export ARC_MODE="local"
  export ARC_DRY_RUN="false"
  export ARC_ADDRESS="$ADDR_MAIN"
  export ARC_POOL_MODE="solo"
  export ARC_POOL_PUBKEY=""
  export ARC_ENABLE_CHARITY_SPLIT="true"
  export ARC_CHARITY_ADDRESS="$ADDR_CHARITY"
  export ARC_STRATUM_LISTEN_ADDR="127.0.0.1"
  export ARC_COOKIE_FILE="${B_DIR}/knots/.cookie"
  export ARC_SUBMITBLOCKS_DIR="${B_DIR}/logs/submitted_blocks"
  export ARC_GATEWAY_LOG_FILE="${B_DIR}/logs/ratum-gateway.log"

  arc_detect_platform
  arc_select_profile "local" ""
  arc_vardiff_for_tier "starter" "local-miner"
  arc_write_bitcoin_conf "${B_DIR}/knots/bitcoin.conf"
  arc_write_gateway_config "${B_DIR}/config/datum_gateway_config.json"
)

jq -e --arg ch "$ADDR_CHARITY" '
  .datum.pool_host == "" and
  .datum.pool_pubkey == "" and
  .datum.pooled_mining_only == false and
  .stratum.vardiff_min == 512 and
  .stratum.username_modifiers.charity[$ch] == 0.005 and
  .stratum.username_modifiers.charity[""] == 0.995
' "${B_DIR}/config/datum_gateway_config.json" >/dev/null \
  && pass "Scenario B solo + 0.5% ~charity (with 0.995 miner share) verified" \
  || fail "Scenario B solo + charity split failed"

# --- Scenario C: Dedicated Cloud Node (VPS) full node ---
C_DIR="${TMP_ROOT}/scenario-c"
(
  export ARC_TEST_UNAME_S="Linux"
  export ARC_TEST_UNAME_M="x86_64"
  export ARC_TEST_RAM_MB="32768"
  export ARC_TEST_DISK_FREE_GB="500"
  export ARC_TEST_HAS_BATTERY="false"
  export ARC_CONFIG_DIR="$C_DIR"
  export ARC_MODE="vps"
  export ARC_DRY_RUN="false"
  export ARC_ADDRESS="$ADDR_MAIN"
  export ARC_POOL_MODE="pool"
  export ARC_POOL_PUBKEY="$TEST_PUBKEY"
  export ARC_ENABLE_CHARITY_SPLIT="false"
  export ARC_STRATUM_LISTEN_ADDR="0.0.0.0"
  export ARC_COOKIE_FILE="${C_DIR}/knots/.cookie"
  export ARC_SUBMITBLOCKS_DIR="${C_DIR}/logs/submitted_blocks"
  export ARC_GATEWAY_LOG_FILE="${C_DIR}/logs/ratum-gateway.log"

  arc_detect_platform
  arc_select_profile "vps" ""
  arc_vardiff_for_tier "large" "vps"
  arc_write_bitcoin_conf "${C_DIR}/knots/bitcoin.conf"
  arc_write_gateway_config "${C_DIR}/config/datum_gateway_config.json"
)

assert_contains "Scenario C VPS prune=0" "${C_DIR}/knots/bitcoin.conf" "prune=0"
assert_contains "Scenario C VPS txindex=1 when prune=0" "${C_DIR}/knots/bitcoin.conf" "txindex=1"
assert_contains "Scenario C VPS listen=1" "${C_DIR}/knots/bitcoin.conf" "listen=1"
jq -e '
  .stratum.listen_addr == "0.0.0.0" and
  .stratum.vardiff_min == 8388608 and
  .api.listen_addr == "127.0.0.1" and
  .api.miner_listen_addr == "127.0.0.1"
' "${C_DIR}/config/datum_gateway_config.json" >/dev/null \
  && pass "Scenario C VPS stratum 0.0.0.0 + loopback APIs verified" \
  || fail "Scenario C VPS gateway config failed"

# --- Scenario D: Pool pubkey placeholder guard ---
if arc_validate_pool_pubkey "pool" "$ARC_PLACEHOLDER_POOL_PUBKEY" "false" >/dev/null 2>&1; then
  fail "Scenario D placeholder pubkey should fail live pooled launch"
else
  pass "Scenario D placeholder pubkey refused for live pooled launch"
fi

if arc_validate_pool_pubkey "pool" "$ARC_PLACEHOLDER_POOL_PUBKEY" "true" >/dev/null 2>&1; then
  pass "Scenario D placeholder pubkey allowed in --dry-run"
else
  fail "Scenario D placeholder pubkey should be allowed in --dry-run"
fi

if arc_validate_pool_pubkey "solo" "$ARC_PLACEHOLDER_POOL_PUBKEY" "false" >/dev/null 2>&1; then
  pass "Scenario D placeholder pubkey ignored in solo mode"
else
  fail "Scenario D placeholder pubkey should be ignored in solo mode"
fi

# --- Scenario E: Static guardrails across install.sh, bin/arc-node, lib/*.sh, and scripts/*.sh ---
CODE_STRIPPED="${TMP_ROOT}/code_stripped.txt"
for f in "${REPO_ROOT}/install.sh" "${REPO_ROOT}/bin/arc-node" "${REPO_ROOT}/lib/"*.sh "${REPO_ROOT}/scripts/"*.sh; do
  [ -r "$f" ] || continue
  # Strip pure comment lines so explanatory notes never trigger false positives.
  awk '!/^[[:space:]]*#/' "$f" >> "$CODE_STRIPPED"
done

for bad in \
  "ocean-xyz/datum_gateway" \
  "linuxserver/bitcoin-knots" \
  "NiceHash" \
  "Bitaxe" \
  "Antminer S19" \
  "Antminer S21" \
  "gateway.toml" \
  "declare -A" \
  "mapfile" \
  "readarray" \
  "|&" \
  "tar --wildcards" \
  "grep -P" \
  "readlink -f" \
  "sed -i" \
  "python3" \
  "/usr/bin/python3" \
  "xxd"
do
  assert_not_contains "Static guardrail forbids '${bad}'" "$CODE_STRIPPED" "$bad"
done

if grep -Eq '(^|[^-[:alnum:]_])timeout[[:space:]]' "$CODE_STRIPPED"; then
  fail "Static guardrail forbids standalone GNU 'timeout'"
else
  pass "Static guardrail forbids standalone GNU 'timeout'"
fi

ARC_PRESET_DIR="${REPO_ROOT}/config/template-presets"
export ARC_PRESET_DIR
for preset_id in arc-standard core-default knots-filtered max-fees; do
  if arc_preset_resolve "$preset_id" ""; then
    pass "preset ${preset_id} validates"
  else
    fail "preset ${preset_id} failed validation"
  fi
done
if arc_preset_resolve "not-a-preset" "" >/dev/null 2>&1; then
  fail "invalid preset id should fail"
else
  pass "invalid preset id is rejected"
fi

if [ "$FAILURES" -ne 0 ]; then
  printf '\nverify_config.sh FAILED (%s failure(s))\n' "$FAILURES" >&2
  exit 1
fi

printf '\nverify_config.sh PASSED all checks.\n'
