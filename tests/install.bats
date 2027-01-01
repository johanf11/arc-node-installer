#!/usr/bin/env bats
# tests/install.bats — Milestone M1 unit & integration tests for arc-node-installer.

setup() {
  REPO_ROOT="$(CDPATH='' cd -- "${BATS_TEST_DIRNAME}/.." && pwd -P)"
  TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-bats.XXXXXX")"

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
  # shellcheck source=lib/service.sh
  . "${REPO_ROOT}/lib/service.sh"
  # shellcheck source=lib/tunnel.sh
  . "${REPO_ROOT}/lib/tunnel.sh"
  # shellcheck source=lib/status_push.sh
  . "${REPO_ROOT}/lib/status_push.sh"

  VALID_P2WPKH="bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
  VALID_P2WSH="bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3"
  VALID_P2TR="bc1p5cyxnuxmeuwuvkwfem96lqzszd02n6xdcjrs20cac6yqjjwudpxqkedrcr"
  VALID_P2PKH="1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa"
  VALID_P2SH="3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy"
  VALID_PUBKEY="$(awk 'BEGIN{for(i=0;i<128;i++) printf "b"}')"
}

teardown() {
  rm -rf "$TEST_TMP"
}

file_mode() {
  stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"
}

# --- lib/address.sh ---

@test "address: accepts valid BIP-173 P2WPKH (lower and upper)" {
  run arc_validate_address "$VALID_P2WPKH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2wpkh" ]

  local upper
  upper="$(printf '%s' "$VALID_P2WPKH" | tr '[:lower:]' '[:upper:]')"
  run arc_validate_address "$upper"
  [ "$status" -eq 0 ]
  [ "$output" = "p2wpkh" ]
}

@test "address: accepts valid BIP-173 P2WSH (32-byte witness v0)" {
  run arc_validate_address "$VALID_P2WSH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2wsh" ]
}

@test "address: accepts valid BIP-350 P2TR (Taproot v1)" {
  run arc_validate_address "$VALID_P2TR"
  [ "$status" -eq 0 ]
  [ "$output" = "p2tr" ]

  run arc_validate_address "bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0"
  [ "$status" -eq 0 ]
  [ "$output" = "p2tr" ]
}

@test "address: accepts valid Base58Check P2PKH (1...) and P2SH (3...)" {
  run arc_validate_address "$VALID_P2PKH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2pkh" ]

  run arc_validate_address "$VALID_P2SH"
  [ "$status" -eq 0 ]
  [ "$output" = "p2sh" ]
}

@test "address: rejects invalid checksums, mixed case, Bech32-on-v1, witness v2, P2A, testnet" {
  run arc_validate_address "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t5"
  [ "$status" -ne 0 ]

  run arc_validate_address "Bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
  [ "$status" -ne 0 ]

  # Bech32 (constant 1) instead of Bech32m on witness v1
  run arc_validate_address "bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqh2y7hd"
  [ "$status" -ne 0 ]

  # Witness v2 (BIP-350 vector)
  run arc_validate_address "bc1zw508d6qejxtdg4y5r3zarvaryvaxxpcs"
  [ "$status" -ne 0 ]

  # Pay-to-Anchor (2-byte v1 program)
  run arc_validate_address "bc1pfeessrawgf"
  [ "$status" -ne 0 ]

  # Bad Base58Check checksum
  run arc_validate_address "1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNb"
  [ "$status" -ne 0 ]

  # Testnet / regtest prefixes
  run arc_validate_address "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx"
  [ "$status" -ne 0 ]
  run arc_validate_address "mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn"
  [ "$status" -ne 0 ]
  run arc_validate_address "2MzQwSSnBHWHqSAqtTVQ6v47XtaisrJa1Vc"
  [ "$status" -ne 0 ]
}

@test "address: rejects xbt1... by default and allows with --allow-legacy-xbt-prefix" {
  local legacy="xbt1qw508d6qejxtdg4y5r3zarvary0c5xw7k9a1b2c"
  run arc_validate_address "$legacy"
  [ "$status" -ne 0 ]

  run arc_validate_address "$legacy" --allow-legacy-xbt-prefix
  [ "$status" -eq 0 ]
  [ "$output" = "legacy-xbt-mock" ]
}

@test "address: rejects WIF, xprv/zprv/tprv, 64-hex, and seed phrases WITHOUT echoing secret" {
  local wif_u wif_c xprv zprv tprv
  wif_u="5$(awk 'BEGIN{for(i=0;i<50;i++) printf "H"}')"
  wif_c="K$(awk 'BEGIN{for(i=0;i<51;i++) printf "y"}')"
  xprv="xprv$(awk 'BEGIN{for(i=0;i<60;i++) printf "a"}')"
  zprv="zprv$(awk 'BEGIN{for(i=0;i<60;i++) printf "b"}')"
  tprv="tprv$(awk 'BEGIN{for(i=0;i<60;i++) printf "c"}')"
  local hex64="deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  local seed12="alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo lima"
  local seed24="${seed12} mike november oscar papa quebec romeo sierra tango uniform victor whiskey xray"

  for secret in "$wif_u" "$wif_c" "$xprv" "$zprv" "$tprv" "$hex64" "$seed12" "$seed24"; do
    run arc_validate_address "$secret"
    [ "$status" -ne 0 ]
    [[ "$output" != *"$secret"* ]]
  done
}

@test "address: arc_sanitize_worker cleans punctuation, spaces, leading dot, and length" {
  run arc_sanitize_worker "  ..My M4 Mac!@# Rig..  "
  [ "$status" -eq 0 ]
  [ "$output" = "My-M4-Mac-Rig" ]

  local long_name
  long_name="$(printf 'w%.0s' $(awk 'BEGIN{for(i=1;i<=70;i++) print i}'))"
  run arc_sanitize_worker "$long_name"
  [ "$status" -eq 0 ]
  [ "${#output}" -eq 48 ]
}

# --- lib/hardware.sh ---

@test "hardware: selects expected profiles for M4 macOS, Intel macOS, Linux desktop, Linux laptop, and VPS" {
  ARC_TEST_UNAME_S="Darwin" ARC_TEST_UNAME_M="arm64" ARC_TEST_CPU_BRAND="Apple M4" ARC_TEST_RAM_MB="16384" ARC_TEST_DISK_FREE_GB="100" ARC_TEST_HAS_BATTERY="true" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_OS" = "macos" ]
  [ "$ARC_ARCH" = "arm64" ]
  [ "$ARC_PROFILE_NAME" = "macOS Apple Silicon / Laptop" ]
  [ "$ARC_PRUNE_MB" -eq 5500 ]
  [ "$ARC_TXINDEX" -eq 0 ]
  [ "$ARC_BLOCKMAXWEIGHT" -eq 785000 ]
  [ "$ARC_BLOCKRESERVEDWEIGHT" -eq 66000 ]

  ARC_TEST_UNAME_S="Darwin" ARC_TEST_UNAME_M="x86_64" ARC_TEST_RAM_MB="16384" ARC_TEST_DISK_FREE_GB="100" ARC_TEST_HAS_BATTERY="true" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_PROFILE_NAME" = "macOS Intel / Laptop" ]
  [ "$ARC_PRUNE_MB" -eq 5500 ]

  ARC_TEST_UNAME_S="Linux" ARC_TEST_UNAME_M="x86_64" ARC_TEST_RAM_MB="32768" ARC_TEST_DISK_FREE_GB="100" ARC_TEST_HAS_BATTERY="false" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_PROFILE_NAME" = "Linux Desktop / Home Server" ]
  [ "$ARC_PRUNE_MB" -eq 10000 ]
  [ "$ARC_DBCACHE_MB" -eq 1024 ]
  [ "$ARC_TXINDEX" -eq 0 ]

  ARC_TEST_UNAME_S="Linux" ARC_TEST_UNAME_M="x86_64" ARC_TEST_RAM_MB="8192" ARC_TEST_DISK_FREE_GB="50" ARC_TEST_HAS_BATTERY="true" arc_detect_platform
  arc_select_profile "local" ""
  [ "$ARC_PROFILE_NAME" = "Linux Laptop / Compact" ]
  [ "$ARC_PRUNE_MB" -eq 5500 ]

  arc_select_profile "vps" ""
  [ "$ARC_PRUNE_MB" -eq 0 ]
  [ "$ARC_TXINDEX" -eq 1 ]

  # Pruned VPS must never enable txindex
  arc_select_profile "vps" "10000"
  [ "$ARC_PRUNE_MB" -eq 10000 ]
  [ "$ARC_TXINDEX" -eq 0 ]
}

@test "hardware: rejects prune-mb below 550 and checks disk preflight" {
  ARC_TEST_UNAME_S="Linux" ARC_TEST_UNAME_M="x86_64" ARC_TEST_DISK_FREE_GB="5" arc_detect_platform
  run arc_select_profile "local" "200"
  [ "$status" -ne 0 ]

  ARC_PRUNE_MB=5500
  run arc_check_preflight "true"
  [ "$status" -eq 0 ]
  [[ "$output" == *"warning"* ]]

  run arc_check_preflight "false"
  [ "$status" -ne 0 ]
}

@test "hardware: arc_detect_lan_ip returns a valid IPv4 address" {
  run arc_detect_lan_ip
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
}

# --- lib/checksums.sh ---

@test "checksums: returns exact pinned SHA-256 values for all 4 MVP OS/arch pairs" {
  run arc_knots_asset macos arm64
  [ "$status" -eq 0 ]
  [[ "$output" == *"bitcoin-29.4.3.knots20260508-arm64-apple-darwin.tar.gz 5c1a8a4df75acde2f15accc4358c678c3597b0244206ba472774e10cf9e86115"* ]]

  run arc_knots_asset macos x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"43fc171bba9b54944b69790ea77bb81b4214ec1f8b54862dd927a380fbcb9d57"* ]]

  run arc_knots_asset linux x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"4c67f1139b668fc3b98e339dd16112c636b2c0f42c2294b98fb92d1d27943e24"* ]]

  run arc_knots_asset linux aarch64
  [ "$status" -eq 0 ]
  [[ "$output" == *"ec968672b3733751c09f3805987bd1962a4a033737d4d9334328f77298b5d7b0"* ]]

  run arc_ratum_asset macos arm64
  [ "$status" -eq 0 ]
  [[ "$output" == *"ratum-gateway-0.1.74-aarch64-macos.tar.gz 147da6b714159f65bc201c635f6429e7cae51fc3c08b5f184378baa0763ac8e7"* ]]

  run arc_ratum_asset macos x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"078696066543998682533bad698e5a17466cbe5c4f8c4fdb14281f90a634d7dd"* ]]

  run arc_ratum_asset linux x86_64
  [ "$status" -eq 0 ]
  [[ "$output" == *"e55e92502fba17923023dd9550c8fa601d1680b4fc233035465765587eb71c15"* ]]

  run arc_ratum_asset linux arm64
  [ "$status" -eq 0 ]
  [[ "$output" == *"281b3b111ac6958530cad507fb3b6ef6d61621bf68225778a1d6c4d776d45d98"* ]]
}

@test "checksums: arc_download_and_verify verifies, extracts nested binary, and blocks tampered/http" {
  local pkg_root="${TEST_TMP}/pkg/nested/bin"
  local archive="${TEST_TMP}/ratum-test.tar.gz"
  local dest="${TEST_TMP}/installed"
  mkdir -p "$pkg_root"
  printf '#!/usr/bin/env bash\necho "ratum-gateway 0.1.74"\n' > "${pkg_root}/ratum-gateway"
  chmod 0755 "${pkg_root}/ratum-gateway"
  tar -czf "$archive" -C "${TEST_TMP}/pkg" .

  local real_sha bad_sha
  real_sha="$(arc_sha256_file "$archive")"
  bad_sha="$(awk 'BEGIN{for(i=0;i<64;i++) printf "0"}')"

  # Reject plain http://
  run arc_download_and_verify "http://example.com/ratum-test.tar.gz" "ratum-test.tar.gz" "$real_sha" "$dest" ratum-gateway
  [ "$status" -ne 0 ]

  # Reject mismatched SHA-256 without installing
  ARC_ALLOW_FILE_URL=1 run arc_download_and_verify "file://${archive}" "ratum-test.tar.gz" "$bad_sha" "$dest" ratum-gateway
  [ "$status" -ne 0 ]
  [ ! -e "${dest}/ratum-gateway" ]

  # Succeed with valid SHA-256
  ARC_ALLOW_FILE_URL=1 run arc_download_and_verify "file://${archive}" "ratum-test.tar.gz" "$real_sha" "$dest" ratum-gateway
  [ "$status" -eq 0 ]
  [ -x "${dest}/ratum-gateway" ]
}

# --- lib/config_gen.sh ---

@test "config_gen: maps all hash tiers and local-miner starter override" {
  arc_vardiff_for_tier starter local-miner
  [ "$ARC_VARDIFF_MIN" -eq 512 ]
  arc_vardiff_for_tier starter spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 4096 ]
  arc_vardiff_for_tier small spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 65536 ]
  arc_vardiff_for_tier medium spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 262144 ]
  arc_vardiff_for_tier large spot-hash
  [ "$ARC_VARDIFF_MIN" -eq 8388608 ]
}

@test "config_gen: writes 0600 bitcoin.conf and datum_gateway_config.json with charity split" {
  export ARC_CONFIG_DIR="${TEST_TMP}/cfg"
  export ARC_ADDRESS="$VALID_P2WPKH"
  export ARC_POOL_MODE="pool"
  export ARC_POOL_PUBKEY="$VALID_PUBKEY"
  export ARC_ENABLE_CHARITY_SPLIT="true"
  export ARC_CHARITY_ADDRESS="$VALID_P2TR"
  export ARC_PRUNE_MB="5500"
  export ARC_TXINDEX="1"
  export ARC_VARDIFF_MIN="65536"

  arc_write_bitcoin_conf "${ARC_CONFIG_DIR}/knots/bitcoin.conf"
  arc_write_gateway_config "${ARC_CONFIG_DIR}/config/datum_gateway_config.json"

  [ "$(file_mode "${ARC_CONFIG_DIR}/knots/bitcoin.conf")" = "600" ]
  [ "$(file_mode "${ARC_CONFIG_DIR}/config/datum_gateway_config.json")" = "600" ]
  if grep -q "txindex=1" "${ARC_CONFIG_DIR}/knots/bitcoin.conf"; then
    return 1
  fi

  jq -e --arg ch "$VALID_P2TR" '
    .stratum.require_address_username == true and
    .stratum.username_modifiers.charity[$ch] == 0.005 and
    .stratum.username_modifiers.charity[""] == 0.995 and
    .api.listen_addr == "127.0.0.1" and
    .api.miner_listen_addr == "127.0.0.1"
  ' "${ARC_CONFIG_DIR}/config/datum_gateway_config.json" >/dev/null
}

# --- install.sh ---

@test "install.sh: --help exits cleanly" {
  run bash "${REPO_ROOT}/install.sh" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Arc Node Installer"* ]]
}

@test "install.sh: --dry-run creates zero files and prints M4/order-card plan" {
  local dry_dir="${TEST_TMP}/never-created"
  run bash "${REPO_ROOT}/install.sh" --dry-run --config-dir "$dry_dir" --address "$VALID_P2WPKH" --worker m4-macbook
  [ "$status" -eq 0 ]
  [ ! -e "$dry_dir" ]
  [[ "$output" == *"blockmaxweight=785000"* ]]
  [[ "$output" == *"blockreservedweight=66000"* ]]
  [[ "$output" == *"MININGRIGRENTALS"* ]]
  [[ "$output" == *"stratum+tcp://stratum.arcxbt.com:23334"* ]]
  [[ "$output" == *"Failover only — skips DATUM, Arc builds the block, billed at the Stratum rate."* ]]
  [[ "$output" == *"25,920 blocks"* ]]
  [[ "$output" == *"https://pool.arcxbt.com/?miner=${VALID_P2WPKH}"* ]]
}

@test "install.sh: rejects secret passed to --address without echoing it" {
  local secret="deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  run bash "${REPO_ROOT}/install.sh" --dry-run --address "$secret"
  [ "$status" -ne 0 ]
  [[ "$output" != *"$secret"* ]]
}

@test "install.sh: blocks live pooled launch when pool_pubkey is still staging placeholder" {
  local cfg_dir="${TEST_TMP}/blocked"
  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --pool-mode pool --pool-pubkey "REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY" \
    --config-dir "$cfg_dir" --address "$VALID_P2WPKH" --worker test-rig
  [ "$status" -ne 0 ]
  [[ "$output" == *"placeholder"* ]]
  [[ "$output" == *"config/pools.json"* ]]
  [[ "$output" == *"profiles.arc_primary.pool_pubkey"* ]]
}

@test "template presets: each built-in preset writes valid Knots weight limits" {
  local preset_id cfg
  ARC_PRESET_DIR="${REPO_ROOT}/config/template-presets"
  export ARC_PRESET_DIR
  for preset_id in arc-standard core-default knots-filtered max-fees; do
    cfg="${TEST_TMP}/${preset_id}"
    run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
      --pool-mode solo --template-preset "$preset_id" \
      --config-dir "$cfg" --address "$VALID_P2WPKH" --worker preset-rig
    [ "$status" -eq 0 ]
    grep -F "blockmaxweight=785000" "${cfg}/knots/bitcoin.conf" >/dev/null
    grep -F "blockreservedweight=66000" "${cfg}/knots/bitcoin.conf" >/dev/null
    grep -F "BEGIN TEMPLATE PRESET ${preset_id}" "${cfg}/knots/bitcoin.conf" >/dev/null
    grep -F "ARC_TEMPLATE_PRESET='${preset_id}'" "${cfg}/config/state.env" >/dev/null
  done
  grep -F "corepolicy=1" "${TEST_TMP}/core-default/knots/bitcoin.conf" >/dev/null
  grep -F "datacarriersize=42" "${TEST_TMP}/knots-filtered/knots/bitcoin.conf" >/dev/null
  grep -F "minrelaytxfee=0.00000100" "${TEST_TMP}/max-fees/knots/bitcoin.conf" >/dev/null
}

@test "template presets: default selection is arc-standard and invalid ids fail" {
  local cfg="${TEST_TMP}/preset-default"
  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --pool-mode solo --config-dir "$cfg" --address "$VALID_P2WPKH" --worker preset-rig
  [ "$status" -eq 0 ]
  grep -F "BEGIN TEMPLATE PRESET arc-standard" "${cfg}/knots/bitcoin.conf" >/dev/null
  [[ "$output" == *"DATUM (your node builds your blocks) · Preset: Arc Standard"* ]]

  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --pool-mode solo --template-preset not-a-preset \
    --config-dir "${TEST_TMP}/preset-bad" --address "$VALID_P2WPKH" --worker preset-rig
  [ "$status" -ne 0 ]
  [[ "$output" == *"Unknown template preset"* ]]
}

@test "template presets: custom path is accepted and arc-node preset set switches cleanly" {
  local cfg="${TEST_TMP}/preset-custom"
  local custom="${TEST_TMP}/custom.json"
  cp "${REPO_ROOT}/config/template-presets/knots-filtered.json" "$custom"
  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --pool-mode solo --template-preset custom --template-config "$custom" \
    --config-dir "$cfg" --address "$VALID_P2WPKH" --worker preset-rig
  [ "$status" -eq 0 ]
  grep -F "datacarriersize=42" "${cfg}/knots/bitcoin.conf" >/dev/null

  run "${REPO_ROOT}/bin/arc-node" --config-dir "$cfg" preset set core-default --no-restart
  [ "$status" -eq 0 ]
  grep -F "BEGIN TEMPLATE PRESET core-default" "${cfg}/knots/bitcoin.conf" >/dev/null
  grep -F "corepolicy=1" "${cfg}/knots/bitcoin.conf" >/dev/null
  run "${REPO_ROOT}/bin/arc-node" --config-dir "$cfg" preset list
  [ "$status" -eq 0 ]
  [[ "$output" == *"arc-standard"* ]]
  run "${REPO_ROOT}/bin/arc-node" --config-dir "$cfg" status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Preset: Core Default"* ]]
}

@test "install.sh: default pool install uses live pubkey from pools.json and leaves charity split off" {
  local pool_dir="${TEST_TMP}/pool-default"
  local live_pk
  live_pk="$(jq -r '.profiles.arc_primary.pool_pubkey' "${REPO_ROOT}/config/pools.json")"
  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --pool-mode pool \
    --config-dir "$pool_dir" --address "$VALID_P2WPKH" --worker pool-rig
  [ "$status" -eq 0 ]
  [[ "$output" != *"~charity"* ]]
  jq -e --arg pk "$live_pk" '
    .datum.pool_pubkey == $pk and
    (.stratum.username_modifiers == null or (.stratum.username_modifiers | length) == 0)
  ' "${pool_dir}/config/datum_gateway_config.json" >/dev/null
}

@test "install.sh: --no-launch --pool-mode solo writes 0700/0600 configs cleanly" {
  local solo_dir="${TEST_TMP}/solo"
  ARC_SKIP_DOWNLOAD=1 run bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch \
    --pool-mode solo --config-dir "$solo_dir" --address "$VALID_P2WPKH" --worker solo-rig
  [ "$status" -eq 0 ]
  [ "$(file_mode "$solo_dir")" = "700" ]
  [ "$(file_mode "${solo_dir}/knots/bitcoin.conf")" = "600" ]
  [ "$(file_mode "${solo_dir}/config/datum_gateway_config.json")" = "600" ]
  [ "$(file_mode "${solo_dir}/config/state.env")" = "600" ]
  jq -e '.datum.pooled_mining_only == false and .datum.pool_host == ""' "${solo_dir}/config/datum_gateway_config.json" >/dev/null
}

@test "install.sh: --no-launch --pool-mode pool works with explicit 128-hex pubkey and charity split" {
  local pool_dir="${TEST_TMP}/pool"
  run bash "${REPO_ROOT}/install.sh" --non-interactive --skip-download --no-launch \
    --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
    --enable-charity-split --charity-address "$VALID_P2TR" \
    --config-dir "$pool_dir" --address "$VALID_P2WPKH" --worker pool-rig
  [ "$status" -eq 0 ]
  [[ "$output" == *"${VALID_P2WPKH}.pool-rig~charity"* ]]
  jq -e --arg pk "$VALID_PUBKEY" --arg ch "$VALID_P2TR" '
    .datum.pool_pubkey == $pk and
    .datum.pooled_mining_only == true and
    .stratum.username_modifiers.charity[$ch] == 0.005 and
    .stratum.username_modifiers.charity[""] == 0.995
  ' "${pool_dir}/config/datum_gateway_config.json" >/dev/null
}

# --- Security hardening regressions ---

@test "config_gen.sh: _arc_json_escape handles backslash, quote, newline, and 0x01 under compat32" {
  run bash -c '
    set -euo pipefail
    shopt -s compat32 2>/dev/null || true
    source "$1"
    raw=$'\''a\\b"c\nd\x01e\tf\rg'\''
    esc="$(_arc_json_escape "$raw")"
    json="$(printf "{\"k\":\"%s\"}" "$esc")"
    printf "%s" "$json" | jq -e --arg exp "$raw" ".k == \$exp" >/dev/null
  ' _ "${REPO_ROOT}/lib/config_gen.sh"
  [ "$status" -eq 0 ]
}

@test "install.sh: rejects invalid --pool-host, javascript: --dashboard-url, and newline --config-dir" {
  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --pool-host 'bad host"inject'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Invalid --pool-host"* ]]

  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --dashboard-url 'javascript:alert(1)'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Invalid --dashboard-url"* ]]

  local nl_dir=$'/tmp/arc-bad\ninjected'
  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --config-dir "$nl_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Invalid --config-dir"* ]]
}

@test "address.sh: arc_check_not_secret rejects leading-newline WIF without echoing it" {
  source "${REPO_ROOT}/lib/address.sh"
  local wif="5HueCGU8rMjxEXxiPuD5BDku4MkFqeZyd4dZ1jvhTVqvbTLvyTJ"
  local payload=$'\n'"${wif}"
  run arc_check_not_secret "$payload"
  [ "$status" -ne 0 ]
  [[ "$output" == *"WIF private key"* ]]
  [[ "$output" != *"$wif"* ]]
}

@test "checksums.sh: arc_download_and_verify rejects Tar-Slip (../evil) archive before extraction" {
  source "${REPO_ROOT}/lib/checksums.sh"
  local src_root="${TEST_TMP}/tarslip-src"
  local archive="${TEST_TMP}/tarslip.tar.gz"
  local dest_dir="${TEST_TMP}/tarslip-dest"
  local escaped_target="${TEST_TMP}/evil"
  mkdir -p "${src_root}/sub"
  printf '#!/bin/sh\necho evil\n' > "${src_root}/evil"
  chmod 0755 "${src_root}/evil"
  # Create an archive preserving a ../evil member path (-P prevents tar from stripping ../).
  tar -czPf "$archive" -C "${src_root}/sub" ../evil

  local sha
  sha="$(arc_sha256_file "$archive")"
  ARC_ALLOW_FILE_URL=1 run arc_download_and_verify "file://${archive}" "tarslip.tar.gz" "$sha" "$dest_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"path traversal"* ]]
  [ ! -e "$escaped_target" ]
  [ ! -e "${dest_dir}/evil" ]
}

@test "install.sh: VPS hash-source defaults config_dir to /etc/arcxbt" {
  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --hash-source vps --address "$VALID_P2WPKH" --worker vps-rig
  [ "$status" -eq 0 ]
  [[ "$output" == *"Install Dir : /etc/arcxbt"* ]]
  [[ "$output" == *"/etc/arcxbt/datum_gateway_config.json"* ]]
  [[ "$output" == *"/etc/arcxbt/state.env"* ]]
  [[ "$output" == *"/var/lib/arcxbt/knots/bitcoin.conf"* ]]
}

# --- Milestone M2: lib/service.sh ---

@test "service.sh: macOS local mode generates M4 Background/LowPriorityIO plists with XML escaping" {
  local la_dir="${TEST_TMP}/LaunchAgents"
  local cfg_dir="${TEST_TMP}/a&b<c>\"'dir"

  ARC_TEST_UNAME_S="Darwin" \
  ARC_LAUNCHAGENTS_DIR="$la_dir" \
  ARC_SERVICE_NO_ACTIVATE=1 \
    run arc_install_services "local" "$cfg_dir" "true"
  [ "$status" -eq 0 ]

  [ -f "${la_dir}/com.arcxbt.knots.plist" ]
  [ -f "${la_dir}/com.arcxbt.ratum-gateway.plist" ]
  [ -f "${la_dir}/com.arcxbt.tunnel.plist" ]
  [ "$(file_mode "${la_dir}/com.arcxbt.knots.plist")" = "600" ]
  [ "$(file_mode "${la_dir}/com.arcxbt.ratum-gateway.plist")" = "600" ]

  # M4 Efficiency-core scheduling on knots plist only
  grep -Fq "<key>ProcessType</key>" "${la_dir}/com.arcxbt.knots.plist"
  grep -Fq "<string>Background</string>" "${la_dir}/com.arcxbt.knots.plist"
  grep -Fq "<key>LowPriorityIO</key>" "${la_dir}/com.arcxbt.knots.plist"
  if grep -Fq "<key>ProcessType</key>" "${la_dir}/com.arcxbt.ratum-gateway.plist"; then
    return 1
  fi

  # XML escaping of &, <, >, ", '
  grep -Fq "a&amp;b&lt;c&gt;&quot;&apos;dir" "${la_dir}/com.arcxbt.knots.plist"
  grep -Fq "a&amp;b&lt;c&gt;&quot;&apos;dir" "${la_dir}/com.arcxbt.ratum-gateway.plist"
}

@test "service.sh: Linux local mode generates systemd --user units with Restart=always and NoNewPrivileges=true" {
  local unit_dir="${TEST_TMP}/systemd-user"
  local cfg_dir="${TEST_TMP}/node%100"

  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
  ARC_SERVICE_NO_ACTIVATE=1 \
    run arc_install_services "local" "$cfg_dir" "true"
  [ "$status" -eq 0 ]

  [ -f "${unit_dir}/arc-knots.service" ]
  [ -f "${unit_dir}/arc-ratum-gateway.service" ]
  [ -f "${unit_dir}/arc-tunnel.service" ]
  [ "$(file_mode "${unit_dir}/arc-knots.service")" = "600" ]

  grep -Fq "Restart=always" "${unit_dir}/arc-knots.service"
  grep -Fq "NoNewPrivileges=true" "${unit_dir}/arc-knots.service"
  grep -Fq "WantedBy=default.target" "${unit_dir}/arc-knots.service"
  grep -Fq "node%%100" "${unit_dir}/arc-knots.service"
  grep -Fq "Restart=always" "${unit_dir}/arc-ratum-gateway.service"
  grep -Fq "NoNewPrivileges=true" "${unit_dir}/arc-ratum-gateway.service"
}

@test "service.sh: VPS mode generates system systemd units under arcnode" {
  local sys_dir="${TEST_TMP}/systemd-system"
  local cfg_dir="${TEST_TMP}/vps-cfg"

  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_SYSTEM_DIR="$sys_dir" \
  ARC_SERVICE_NO_ACTIVATE=1 \
    run arc_install_services "vps" "$cfg_dir" "false"
  [ "$status" -eq 0 ]

  [ -f "${sys_dir}/arc-knots.service" ]
  [ -f "${sys_dir}/arc-ratum-gateway.service" ]
  [ ! -e "${sys_dir}/arc-tunnel.service" ]
  grep -Fq "User=arcnode" "${sys_dir}/arc-knots.service"
  grep -Fq "Group=arcnode" "${sys_dir}/arc-knots.service"
  grep -Fq "LimitNOFILE=65535" "${sys_dir}/arc-knots.service"
  grep -Fq "PrivateTmp=true" "${sys_dir}/arc-knots.service"
  grep -Fq "NoNewPrivileges=true" "${sys_dir}/arc-knots.service"
  grep -Fq "WantedBy=multi-user.target" "${sys_dir}/arc-knots.service"
}

@test "service.sh: arc_configure_shell_path is idempotent on macOS and Linux" {
  local mac_home="${TEST_TMP}/mac-home"
  local lin_home="${TEST_TMP}/lin-home"
  mkdir -p "$mac_home" "$lin_home"

  ARC_TEST_UNAME_S="Darwin" ARC_SHELL_HOME="$mac_home" arc_configure_shell_path "${mac_home}/.arcxbt/bin"
  ARC_TEST_UNAME_S="Darwin" ARC_SHELL_HOME="$mac_home" arc_configure_shell_path "${mac_home}/.arcxbt/bin"
  [ "$(grep -Fc "# Added by arc-node-installer" "${mac_home}/.zshrc")" -eq 1 ]
  [ "$(grep -Fc "# Added by arc-node-installer" "${mac_home}/.zprofile")" -eq 1 ]
  grep -Fq '.arcxbt/bin' "${mac_home}/.zshrc"

  ARC_TEST_UNAME_S="Linux" ARC_SHELL_HOME="$lin_home" arc_configure_shell_path "${lin_home}/.arcxbt/bin"
  ARC_TEST_UNAME_S="Linux" ARC_SHELL_HOME="$lin_home" arc_configure_shell_path "${lin_home}/.arcxbt/bin"
  [ "$(grep -Fc "# Added by arc-node-installer" "${lin_home}/.bashrc")" -eq 1 ]
  grep -Fq '.arcxbt/bin' "${lin_home}/.bashrc"
}

@test "service.sh: XML and systemd escapers work identically under shopt -s compat32" {
  run bash -c '
    set -euo pipefail
    shopt -s compat32 2>/dev/null || true
    source "$1"
    xml_out="$(_arc_xml_escape "a&b<c>\"'\''d")"
    [ "$xml_out" = "a&amp;b&lt;c&gt;&quot;&apos;d" ]
    sd_out="$(_arc_systemd_escape_arg "/opt/a\\b\"c%d")"
    [ "$sd_out" = "\"/opt/a\\\\b\\\"c%%d\"" ]
  ' _ "${REPO_ROOT}/lib/service.sh"
  [ "$status" -eq 0 ]
}

# --- Milestone M2: bin/arc-node & install.sh wiring ---

@test "install.sh: installs bin/arc-node and service units when not --no-launch" {
  local inst_dir="${TEST_TMP}/inst-m2"
  local unit_dir="${TEST_TMP}/inst-units"

  ARC_SKIP_DOWNLOAD=1 \
  ARC_SERVICE_NO_ACTIVATE=1 \
  ARC_SKIP_LOCAL_SYMLINK=1 \
  ARC_SKIP_SHELL_PATH=1 \
  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run bash "${REPO_ROOT}/install.sh" --non-interactive \
      --pool-mode solo --config-dir "$inst_dir" \
      --address "$VALID_P2WPKH" --worker m2-rig
  [ "$status" -eq 0 ]
  [ -x "${inst_dir}/bin/arc-node" ]
  [ -f "${inst_dir}/lib/service.sh" ]
  [ -f "${unit_dir}/arc-knots.service" ]
  [ -f "${unit_dir}/arc-ratum-gateway.service" ]
}

@test "arc-node: status, rental-card, verify --mode mock, and logs work on installed dir" {
  local node_dir="${TEST_TMP}/node-cli"
  local unit_dir="${TEST_TMP}/node-units"

  ARC_SKIP_DOWNLOAD=1 \
  ARC_SERVICE_NO_ACTIVATE=1 \
  ARC_SKIP_LOCAL_SYMLINK=1 \
  ARC_SKIP_SHELL_PATH=1 \
  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
    bash "${REPO_ROOT}/install.sh" --non-interactive \
      --pool-mode solo --config-dir "$node_dir" \
      --address "$VALID_P2WPKH" --worker cli-rig >/dev/null

  printf 'gateway-line-1\ngateway-line-2\n' > "${node_dir}/logs/ratum-gateway.log"

  ARC_SERVICE_NO_ACTIVATE=1 ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${node_dir}/bin/arc-node" --config-dir "$node_dir" status
  [ "$status" -eq 0 ]
  [[ "$output" == *"$VALID_P2WPKH"* ]]

  run "${node_dir}/bin/arc-node" --config-dir "$node_dir" rental-card
  [ "$status" -eq 0 ]
  [[ "$output" == *"MININGRIGRENTALS"* ]]
  [[ "$output" == *"25,920 blocks"* ]]

  run "${node_dir}/bin/arc-node" --config-dir "$node_dir" verify --mode mock --verbose
  [ "$status" -eq 0 ]
  [[ "$output" == *"All verification stages passed"* ]]

  run "${node_dir}/bin/arc-node" --config-dir "$node_dir" logs gateway --no-follow -n 1
  [ "$status" -eq 0 ]
  [ "$output" = "gateway-line-2" ]
}

@test "arc-node: switch-pool atomically switches solo/arc/custom, preserves admin_password, blocks placeholder" {
  local sp_dir="${TEST_TMP}/switch-pool"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --config-dir "$sp_dir" --address "$VALID_P2WPKH" --worker sp-rig >/dev/null

  local orig_pw
  orig_pw="$(jq -r '.api.admin_password' "${sp_dir}/config/datum_gateway_config.json")"

  # Switch to solo
  run "${sp_dir}/bin/arc-node" --config-dir "$sp_dir" switch-pool solo --no-restart
  [ "$status" -eq 0 ]
  [ "$(file_mode "${sp_dir}/config/datum_gateway_config.json")" = "600" ]
  jq -e --arg pw "$orig_pw" '
    .datum.pooled_mining_only == false and
    .datum.pool_host == "" and
    .datum.pool_pubkey == "" and
    .api.admin_password == $pw
  ' "${sp_dir}/config/datum_gateway_config.json" >/dev/null

  # Refuses switching to arc when placeholder pubkey is supplied
  run "${sp_dir}/bin/arc-node" --config-dir "$sp_dir" switch-pool arc \
    --pool-pubkey "REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY" --no-restart
  [ "$status" -ne 0 ]
  [[ "$output" == *"placeholder"* ]]

  # Switching to arc without --pool-pubkey uses the live 128-hex key from pools.json
  local live_pk
  live_pk="$(jq -r '.profiles.arc_primary.pool_pubkey' "${REPO_ROOT}/config/pools.json")"
  run "${sp_dir}/bin/arc-node" --config-dir "$sp_dir" switch-pool arc --no-restart
  [ "$status" -eq 0 ]
  jq -e --arg pk "$live_pk" --arg pw "$orig_pw" '
    .datum.pooled_mining_only == true and
    .datum.pool_host == "datum.arcxbt.com" and
    .datum.pool_port == 23335 and
    .datum.pool_pubkey == $pk and
    .api.admin_password == $pw
  ' "${sp_dir}/config/datum_gateway_config.json" >/dev/null

  # Switch to custom with explicit 128-hex pubkey
  run "${sp_dir}/bin/arc-node" --config-dir "$sp_dir" switch-pool custom \
    --pool-host "datum.custom.example" --pool-port 23335 --pool-pubkey "$VALID_PUBKEY" --no-restart
  [ "$status" -eq 0 ]
  jq -e --arg pk "$VALID_PUBKEY" --arg pw "$orig_pw" '
    .datum.pooled_mining_only == true and
    .datum.pool_host == "datum.custom.example" and
    .datum.pool_port == 23335 and
    .datum.pool_pubkey == $pk and
    .api.admin_password == $pw
  ' "${sp_dir}/config/datum_gateway_config.json" >/dev/null
}

@test "arc-node: uninstall preserves knots/ chainstate unless --purge-data --yes is passed" {
  local un_dir="${TEST_TMP}/uninstall-test"
  local unit_dir="${TEST_TMP}/uninstall-units"

  ARC_SKIP_DOWNLOAD=1 \
  ARC_SERVICE_NO_ACTIVATE=1 \
  ARC_SKIP_LOCAL_SYMLINK=1 \
  ARC_SKIP_SHELL_PATH=1 \
  ARC_TEST_UNAME_S="Linux" \
  ARC_SYSTEMD_USER_DIR="$unit_dir" \
    bash "${REPO_ROOT}/install.sh" --non-interactive \
      --pool-mode solo --config-dir "$un_dir" \
      --address "$VALID_P2WPKH" --worker un-rig >/dev/null

  # Simulate synced blockchain data inside knots/
  mkdir -p "${un_dir}/knots/blocks"
  printf 'chainstate-sentinel\n' > "${un_dir}/knots/blocks/blk00000.dat"

  # Default uninstall must remove services/configs/binaries while PRESERVING knots/
  ARC_SERVICE_NO_ACTIVATE=1 ARC_TEST_UNAME_S="Linux" ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${un_dir}/bin/arc-node" --config-dir "$un_dir" uninstall
  [ "$status" -eq 0 ]
  [ ! -e "${unit_dir}/arc-knots.service" ]
  [ ! -e "${unit_dir}/arc-ratum-gateway.service" ]
  [ ! -e "${un_dir}/config/datum_gateway_config.json" ]
  [ ! -e "${un_dir}/bin/arc-node" ]
  [ -f "${un_dir}/knots/blocks/blk00000.dat" ]

  # --purge-data without --yes in non-interactive mode must refuse and preserve knots/
  ARC_SERVICE_NO_ACTIVATE=1 ARC_TEST_UNAME_S="Linux" ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${REPO_ROOT}/bin/arc-node" --config-dir "$un_dir" uninstall --purge-data
  [ "$status" -ne 0 ]
  [ -f "${un_dir}/knots/blocks/blk00000.dat" ]

  # --purge-data --yes removes knots/
  ARC_SERVICE_NO_ACTIVATE=1 ARC_TEST_UNAME_S="Linux" ARC_SYSTEMD_USER_DIR="$unit_dir" \
    run "${REPO_ROOT}/bin/arc-node" --config-dir "$un_dir" uninstall --purge-data --yes
  [ "$status" -eq 0 ]
  [ ! -e "${un_dir}/knots" ]
}

# --- Milestone M2 Security Hardening Regressions ---

@test "arc-node: uninstall refuses /, \$HOME, relative paths, .. traversal, and non-ArcXBT dirs" {
  local random_dir="${TEST_TMP}/unrelated-user-docs"
  mkdir -p "${random_dir}/config"
  printf 'precious\n' > "${random_dir}/config/notes.txt"

  for bad_dir in "/" "$HOME" "." "relative/path" "${TEST_TMP}/../escape" "$random_dir"; do
    ARC_SERVICE_NO_ACTIVATE=1 \
      run "${REPO_ROOT}/bin/arc-node" --config-dir "$bad_dir" uninstall --purge-data --yes
    [ "$status" -ne 0 ]
  done

  # Unrelated directory must remain untouched
  [ -f "${random_dir}/config/notes.txt" ]
}

@test "service.sh: arc_configure_shell_path preserves 0600 mode and symlinked dotfiles" {
  local dot_home="${TEST_TMP}/dot-home"
  local dot_repo="${TEST_TMP}/dotfiles-repo"
  mkdir -p "$dot_home" "$dot_repo"

  printf '# private zshrc\n' > "${dot_repo}/zshrc"
  chmod 0600 "${dot_repo}/zshrc"
  ln -s "${dot_repo}/zshrc" "${dot_home}/.zshrc"

  ARC_TEST_UNAME_S="Darwin" ARC_SHELL_HOME="$dot_home" arc_configure_shell_path "${dot_home}/.arcxbt/bin"

  # Symlink must still be a symlink and target must keep 0600 permissions
  [ -L "${dot_home}/.zshrc" ]
  [ "$(file_mode "${dot_repo}/zshrc")" = "600" ]
  grep -Fq "# Added by arc-node-installer" "${dot_repo}/zshrc"
}

@test "arc-node: switch-pool preserves api.admin_password when jq is unavailable" {
  local nojq_dir="${TEST_TMP}/nojq-sp"
  local nojq_bin="${TEST_TMP}/nojq-path"
  mkdir -p "$nojq_bin"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --config-dir "$nojq_dir" --address "$VALID_P2WPKH" --worker nojq-rig >/dev/null

  local orig_pw
  orig_pw="$(jq -r '.api.admin_password' "${nojq_dir}/config/datum_gateway_config.json")"

  # Build a minimal PATH without jq (symlinking standard POSIX tools)
  local tool
  for tool in bash sh awk sed grep tr rm mv cp chmod mkdir mktemp dirname basename cat stat uname openssl od dd; do
    local tpath
    tpath="$(command -v "$tool" 2>/dev/null || true)"
    [ -n "$tpath" ] && ln -sf "$tpath" "${nojq_bin}/${tool}"
  done

  PATH="$nojq_bin" run "${nojq_dir}/bin/arc-node" --config-dir "$nojq_dir" switch-pool solo --no-restart
  [ "$status" -eq 0 ]
  jq -e --arg pw "$orig_pw" '
    .datum.pooled_mining_only == false and
    .api.admin_password == $pw and
    .api.listen_addr == "127.0.0.1" and
    .api.miner_listen_addr == "127.0.0.1"
  ' "${nojq_dir}/config/datum_gateway_config.json" >/dev/null
}

# --- Milestone M3: lib/status_push.sh (ADR-009) ---

@test "status_push.sh: arc_gen_pair_code uses unambiguous ARC-XXXX alphabet and arc_gen_status_token returns 48 hex" {
  local i code tok
  for i in 1 2 3 4 5; do
    code="$(arc_gen_pair_code)"
    [[ "$code" =~ ^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$ ]]
    # Must never contain ambiguous characters 0, O, 1, I
    [[ "$code" != *0* ]]
    [[ "$code" != *O* ]]
    [[ "$code" != *1* ]]
    [[ "$code" != *I* ]]
  done

  tok="$(arc_gen_status_token)"
  [[ "$tok" =~ ^[0-9a-f]{48}$ ]]
}

@test "status_push.sh: arc_build_status_payload enforces strict zero-secret allowlist and strips private IPs" {
  local canary_token="abcdef0123456789abcdef0123456789abcdef0123456789"
  local canary_pw="998877665544332211009988776655443322110099887766"
  local canary_wif="5HueCGU8rMjxEXxiPuD5BDku4MkFqeZyd4dZ1jvhTVqvbTLvyTJ"
  local canary_cookie="/Users/alice/.arcxbt/knots/.cookie"
  local canary_conf="/Users/alice/.arcxbt/knots/bitcoin.conf"

  local payload
  payload="$(
    ARC_NODE_PAIR_CODE="ARC-7K2M" \
    ARC_NODE_STATUS_TOKEN="$canary_token" \
    ARC_PRESERVE_ADMIN_PASSWORD="$canary_pw" \
    ARC_COOKIE_FILE="$canary_cookie" \
    ARC_CONFIG_DIR="/Users/alice/.arcxbt" \
    ARC_SUBMITBLOCKS_DIR="/Users/alice/.arcxbt/logs/submitted_blocks" \
    ARC_GATEWAY_LOG_FILE="/Users/alice/.arcxbt/logs/ratum-gateway.log" \
    ARC_SECRET_WIF="$canary_wif" \
    ARC_BITCOIN_CONF="$canary_conf" \
    ARC_ADDRESS="$VALID_P2WPKH" \
    ARC_WORKER="m4-macbook" \
    ARC_MODE="local" \
    ARC_POOL_MODE="pool" \
    ARC_POOL_HOST="datum.arcxbt.com" \
    ARC_POOL_PORT="23335" \
    ARC_HASH_TIER="small" \
    ARC_MRR_PASSWORD_HINT="d=232830" \
    ARC_TUNNEL_MODE="custom" \
    ARC_TUNNEL_ENDPOINT="192.168.1.50:23334" \
    ARC_STATUS_NODE_RUNNING="true" \
    ARC_STATUS_NODE_SYNCED="false" \
    ARC_STATUS_NODE_PROGRESS_PCT="64.2" \
    ARC_STATUS_NODE_TIP_HEIGHT="980120" \
    ARC_STATUS_GW_RUNNING="true" \
    ARC_STATUS_GW_POOL_CONNECTED="true" \
    ARC_STATUS_STRATUM_READY="true" \
    ARC_STATUS_UPDATED_AT="2026-12-26T21:14:00Z" \
      arc_build_status_payload
  )"

  # Must be valid JSON matching ADR-009 §4.4 schema, with private LAN IP redacted to null
  printf '%s' "$payload" | jq -e --arg addr "$VALID_P2WPKH" '
    .pair_code == "ARC-7K2M" and
    .miner_address == $addr and
    .worker_name == "m4-macbook" and
    .node.running == true and
    .node.synced == false and
    .node.progress_pct == 64.2 and
    .node.tip_height == 980120 and
    .node.mode == "local" and
    .gateway.running == true and
    .gateway.pool_connected == true and
    .gateway.pool_host == "datum.arcxbt.com" and
    .gateway.pool_port == 23335 and
    .stratum.ready == true and
    .stratum.reachability == "tunnel" and
    .stratum.public_host == null and
    .stratum.public_port == null and
    .stratum.hash_tier == "small" and
    .stratum.password_hint == "d=232830" and
    .error_code == null and
    .updated_at == "2026-12-26T21:14:00Z"
  ' >/dev/null

  # Assert ZERO secrets, local paths, or private IPs appear anywhere in the payload
  [[ "$payload" != *"$canary_token"* ]]
  [[ "$payload" != *"$canary_pw"* ]]
  [[ "$payload" != *"$canary_wif"* ]]
  [[ "$payload" != *".cookie"* ]]
  [[ "$payload" != *"admin_password"* ]]
  [[ "$payload" != *"bitcoin.conf"* ]]
  [[ "$payload" != *"/Users/"* ]]
  [[ "$payload" != *"/home/"* ]]
  [[ "$payload" != *"192.168.1.50"* ]]
}

@test "status_push.sh: arc_push_node_status uses HTTPS + bearer config file, is non-fatal offline, and no-ops under --no-telemetry" {
  local mock_curl="${TEST_TMP}/mock-curl"
  local log_args="${TEST_TMP}/curl-args.log"
  local log_hdr="${TEST_TMP}/curl-hdr.log"
  local log_body="${TEST_TMP}/curl-body.json"
  local tok="11223344556677889900aabbccddeeff1122334455667788"

  cat > "$mock_curl" <<'EOF_MOCK_CURL'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$ARC_MOCK_ARGS_LOG"
while [ "$#" -gt 0 ]; do
  case "$1" in
    -K)
      cat "$2" > "$ARC_MOCK_HDR_LOG"
      shift 2 ;;
    *)
      shift ;;
  esac
done
cat > "$ARC_MOCK_BODY_LOG"
exit "${ARC_MOCK_CURL_EXIT:-0}"
EOF_MOCK_CURL
  chmod 0755 "$mock_curl"

  # 1. --no-telemetry sends ZERO requests
  ARC_TELEMETRY_DISABLED="true" \
  ARC_NODE_PAIR_CODE="ARC-7K2M" \
  ARC_NODE_STATUS_TOKEN="$tok" \
  ARC_ADDRESS="$VALID_P2WPKH" \
  ARC_WORKER="m4-macbook" \
  ARC_TEST_CURL_BIN="$mock_curl" \
  ARC_MOCK_ARGS_LOG="$log_args" \
  ARC_MOCK_HDR_LOG="$log_hdr" \
  ARC_MOCK_BODY_LOG="$log_body" \
    run arc_push_node_status "https://pool.arcxbt.com"
  [ "$status" -eq 0 ]
  [ ! -e "$log_args" ]

  # 2. Normal push sends HTTPS POST with token in -K file (never in argv or stdout)
  ARC_TELEMETRY_DISABLED="false" \
  ARC_DRY_RUN="false" \
  ARC_NODE_PAIR_CODE="ARC-7K2M" \
  ARC_NODE_STATUS_TOKEN="$tok" \
  ARC_ADDRESS="$VALID_P2WPKH" \
  ARC_WORKER="m4-macbook" \
  ARC_TEST_CURL_BIN="$mock_curl" \
  ARC_MOCK_ARGS_LOG="$log_args" \
  ARC_MOCK_HDR_LOG="$log_hdr" \
  ARC_MOCK_BODY_LOG="$log_body" \
    run arc_push_node_status "https://pool.arcxbt.com"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$tok"* ]]
  [ -f "$log_args" ]
  grep -Fq -- "--proto" "$log_args"
  grep -Fq -- "=https" "$log_args"
  grep -Fq -- "https://pool.arcxbt.com/api/node-status" "$log_args"
  if grep -Fq "$tok" "$log_args"; then
    return 1
  fi
  grep -Fq "Authorization: Bearer ${tok}" "$log_hdr"
  jq -e '.pair_code == "ARC-7K2M"' "$log_body" >/dev/null

  # 3. Non-fatal on offline / curl error (exit 28)
  ARC_TELEMETRY_DISABLED="false" \
  ARC_DRY_RUN="false" \
  ARC_NODE_PAIR_CODE="ARC-7K2M" \
  ARC_NODE_STATUS_TOKEN="$tok" \
  ARC_ADDRESS="$VALID_P2WPKH" \
  ARC_WORKER="m4-macbook" \
  ARC_TEST_CURL_BIN="$mock_curl" \
  ARC_MOCK_CURL_EXIT="28" \
  ARC_MOCK_ARGS_LOG="$log_args" \
  ARC_MOCK_HDR_LOG="$log_hdr" \
  ARC_MOCK_BODY_LOG="$log_body" \
    run arc_push_node_status "https://pool.arcxbt.com"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$tok"* ]]
}

@test "status_push.sh: arc_open_dashboard_url gates browser launch on dry-run, non-interactive, and --no-browser" {
  local mock_open="${TEST_TMP}/mock-open"
  local open_log="${TEST_TMP}/open.log"
  cat > "$mock_open" <<EOF_OPEN
#!/usr/bin/env bash
printf '%s\n' "\$1" >> "${open_log}"
EOF_OPEN
  chmod 0755 "$mock_open"

  # Dry-run: prints URL, never opens browser
  ARC_DRY_RUN="true" ARC_INTERACTIVE="true" ARC_TEST_BROWSER_CMD="$mock_open" \
    run arc_open_dashboard_url "ARC-7K2M" "https://pool.arcxbt.com" "false"
  [ "$status" -eq 0 ]
  [ "$output" = "https://pool.arcxbt.com/my-node?code=ARC-7K2M" ]
  [ ! -e "$open_log" ]

  # --no-browser: prints URL, never opens browser
  ARC_DRY_RUN="false" ARC_NO_BROWSER="true" ARC_INTERACTIVE="true" ARC_TEST_BROWSER_CMD="$mock_open" \
    run arc_open_dashboard_url "ARC-7K2M" "https://pool.arcxbt.com" "false"
  [ "$status" -eq 0 ]
  [ ! -e "$open_log" ]

  # --non-interactive: prints URL, never opens browser
  ARC_DRY_RUN="false" ARC_NO_BROWSER="false" ARC_NON_INTERACTIVE="true" ARC_TEST_BROWSER_CMD="$mock_open" \
    run arc_open_dashboard_url "ARC-7K2M" "https://pool.arcxbt.com" "false"
  [ "$status" -eq 0 ]
  [ ! -e "$open_log" ]

  # Explicit force_open=true (arc-node link --open): opens browser
  ARC_DRY_RUN="false" ARC_NO_BROWSER="false" ARC_NON_INTERACTIVE="false" ARC_TEST_BROWSER_CMD="$mock_open" \
    arc_open_dashboard_url "ARC-7K2M" "https://pool.arcxbt.com" "true" >/dev/null
  sleep 0.2
  [ -f "$open_log" ]
  grep -Fq "https://pool.arcxbt.com/my-node?code=ARC-7K2M" "$open_log"
}

@test "status_push.sh: _arc_json_escape and arc_build_status_payload work under shopt -s compat32" {
  run bash -c '
    set -euo pipefail
    shopt -s compat32 2>/dev/null || true
    source "$1"
    raw=$'\''m4\\mac"rig\t1'\''
    ARC_NODE_PAIR_CODE="ARC-9Z4P" \
    ARC_ADDRESS="bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4" \
    ARC_WORKER="$raw" \
    ARC_STATUS_PUBLIC_HOST="ingress.arcxbt.com" \
    ARC_STATUS_PUBLIC_PORT="31422" \
    ARC_TUNNEL_MODE="auto" \
      payload="$(arc_build_status_payload)"
    printf "%s" "$payload" | jq -e --arg w "$raw" ".worker_name == \$w and .stratum.public_host == \"ingress.arcxbt.com\" and .stratum.public_port == 31422" >/dev/null
  ' _ "${REPO_ROOT}/lib/status_push.sh"
  [ "$status" -eq 0 ]
}

# --- Milestone M3: lib/tunnel.sh ---

@test "tunnel.sh: arc_configure_tunnel handles auto (0600 tunnel.conf), custom, and none" {
  local tun_dir="${TEST_TMP}/tun-cfg"

  ARC_DRY_RUN="false" arc_configure_tunnel "auto" "" "$tun_dir" "${tun_dir}/bin"
  [ "$ARC_TUNNEL_MODE" = "auto" ]
  [ -f "${tun_dir}/config/tunnel.conf" ]
  [ "$(file_mode "${tun_dir}/config/tunnel.conf")" = "600" ]
  grep -Fq "relay_host=ingress.arcxbt.com" "${tun_dir}/config/tunnel.conf"
  grep -Fq "local_host=127.0.0.1" "${tun_dir}/config/tunnel.conf"

  arc_configure_tunnel "custom" "stratum.example.com:23334" "$tun_dir" "${tun_dir}/bin"
  [ "$ARC_TUNNEL_MODE" = "custom" ]
  [ "$ARC_TUNNEL_ENDPOINT" = "stratum.example.com:23334" ]

  run arc_configure_tunnel "custom" "bad-endpoint-no-port" "$tun_dir" "${tun_dir}/bin"
  [ "$status" -ne 0 ]

  arc_configure_tunnel "none" "" "$tun_dir" "${tun_dir}/bin"
  [ "$ARC_TUNNEL_MODE" = "none" ]
  [ -z "$ARC_TUNNEL_ENDPOINT" ]
}

@test "tunnel.sh: arc_probe_stratum_local succeeds against mock mining.subscribe responder and fails on closed port" {
  # Pick an ephemeral high port and launch a one-shot mock Stratum responder via nc.
  local port=38471
  (
    if [ "$(uname -s)" = "Darwin" ]; then
      printf '{"id":1,"result":[[["mining.notify","1"]],"deadbeef",4],"error":null}\n' \
        | nc -l "$port" >/dev/null 2>&1 || true
    else
      printf '{"id":1,"result":[[["mining.notify","1"]],"deadbeef",4],"error":null}\n' \
        | nc -l -p "$port" -q 1 >/dev/null 2>&1 || true
    fi
  ) &
  local srv_pid=$!
  sleep 0.2

  run arc_probe_stratum_local "127.0.0.1" "$port" 2
  wait "$srv_pid" 2>/dev/null || true
  [ "$status" -eq 0 ]

  # Closed port must fail cleanly
  run arc_probe_stratum_local "127.0.0.1" 38479 1
  [ "$status" -ne 0 ]
}

@test "tunnel.sh: arc_probe_tcp_external rejects private/loopback IPs and validates HTTPS probe endpoint" {
  run arc_probe_tcp_external "127.0.0.1" "23334"
  [ "$status" -ne 0 ]
  [[ "$output" == *"private/loopback"* ]]

  run arc_probe_tcp_external "192.168.1.25" "23334"
  [ "$status" -ne 0 ]
  [[ "$output" == *"private/loopback"* ]]

  local mock_curl="${TEST_TMP}/mock-probe-curl"
  cat > "$mock_curl" <<'EOF_PROBE_CURL'
#!/usr/bin/env bash
printf '{"reachable":true}\n'
EOF_PROBE_CURL
  chmod 0755 "$mock_curl"

  ARC_TEST_CURL_BIN="$mock_curl" \
    run arc_probe_tcp_external "203.0.113.10" "23334" "https://pool.arcxbt.com/api/probe-tcp" 3
  [ "$status" -eq 0 ]

  # Non-HTTPS probe_url must be rejected
  ARC_TEST_CURL_BIN="$mock_curl" \
    run arc_probe_tcp_external "203.0.113.10" "23334" "http://insecure.example/probe" 3
  [ "$status" -ne 0 ]
}

# --- Milestone M3: install.sh & arc-node link / watch ---

@test "install.sh & arc-node: paired link, --no-telemetry, and watch --once work without leaking status token" {
  local m3_dir="${TEST_TMP}/m3-node"
  local m3_notel="${TEST_TMP}/m3-notel"
  local mock_curl="${TEST_TMP}/m3-curl"
  local curl_log="${TEST_TMP}/m3-curl.log"

  cat > "$mock_curl" <<'EOF_M3_CURL'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$ARC_M3_CURL_LOG"
printf '{"valid_shares":12,"hashrate_ths":98.4}\n'
EOF_M3_CURL
  chmod 0755 "$mock_curl"

  # 1. Install with telemetry enabled (--no-launch, --no-browser): saves 0600 state.env with ARC-XXXX & 48-hex token, never prints token
  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    run bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser \
      --pool-mode solo --config-dir "$m3_dir" --address "$VALID_P2WPKH" --worker m3-rig
  [ "$status" -eq 0 ]
  [ "$(file_mode "${m3_dir}/config/state.env")" = "600" ]
  [[ "$output" == *"/my-node?code=ARC-"* ]]

  local saved_tok
  saved_tok="$(awk -F"'" '/^ARC_NODE_STATUS_TOKEN=/ {print $2}' "${m3_dir}/config/state.env")"
  [[ "$saved_tok" =~ ^[0-9a-f]{48}$ ]]
  [[ "$output" != *"$saved_tok"* ]]

  # 2. arc-node link prints paired URL and pushes heartbeat without leaking token
  ARC_TEST_CURL_BIN="$mock_curl" ARC_M3_CURL_LOG="$curl_log" \
    run "${m3_dir}/bin/arc-node" --config-dir "$m3_dir" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"https://pool.arcxbt.com/my-node?code=ARC-"* ]]
  [[ "$output" != *"$saved_tok"* ]]
  grep -Fq "/api/node-status" "$curl_log"

  # 3. arc-node watch --once polls stats and prints share summary
  ARC_TEST_CURL_BIN="$mock_curl" ARC_M3_CURL_LOG="$curl_log" \
    run "${m3_dir}/bin/arc-node" --config-dir "$m3_dir" watch --once
  [ "$status" -eq 0 ]
  [[ "$output" == *"valid_shares=12"* ]]
  [[ "$output" == *"25,920 blocks"* ]]
  [[ "$output" != *"$saved_tok"* ]]

  # 4. Install with --no-telemetry disables pairing and sends ZERO status push requests
  rm -f "$curl_log"
  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    run bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-telemetry \
      --pool-mode solo --config-dir "$m3_notel" --address "$VALID_P2WPKH" --worker notel-rig
  [ "$status" -eq 0 ]
  [[ "$output" != *"/my-node?code="* ]]
  grep -Fq "ARC_TELEMETRY_DISABLED='true'" "${m3_notel}/config/state.env"

  ARC_TEST_CURL_BIN="$mock_curl" ARC_M3_CURL_LOG="$curl_log" \
    run "${m3_notel}/bin/arc-node" --config-dir "$m3_notel" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"telemetry is disabled"* ]]
  [ ! -e "$curl_log" ]
}

# --- Milestone M4: scripts/bundle.sh, standalone dist/install.sh & dist/arc-node ---

@test "bundle.sh: produces deterministic dist/ assets, valid BLAKE2BSUMS/SHA256SUMS/checksums.json, and rejects bad --version" {
  local out_a="${TEST_TMP}/dist-a"
  local out_b="${TEST_TMP}/dist-b"

  # Reject invalid version strings (JSON injection guardrail)
  run bash "${REPO_ROOT}/scripts/bundle.sh" --out "$out_a" --version '1.0.0", "evil": true'
  [ "$status" -ne 0 ]

  bash "${REPO_ROOT}/scripts/bundle.sh" --out "$out_a" --version "1.0.0"
  bash "${REPO_ROOT}/scripts/bundle.sh" --out "$out_b" --version "1.0.0"

  # Byte-for-byte reproducibility across runs
  cmp -s "${out_a}/install.sh" "${out_b}/install.sh"
  cmp -s "${out_a}/arc-node" "${out_b}/arc-node"
  cmp -s "${out_a}/BLAKE2BSUMS" "${out_b}/BLAKE2BSUMS"
  cmp -s "${out_a}/SHA256SUMS" "${out_b}/SHA256SUMS"
  cmp -s "${out_a}/checksums.json" "${out_b}/checksums.json"

  # Checksum manifest schema & verification
  jq -e '
    .schema_version == 1 and
    .version == "1.0.0" and
    .primary_algorithm == "blake2b-256" and
    .secondary_algorithm == "sha256" and
    (.assets["install.sh"].blake2b_256 | test("^[0-9a-f]{64}$")) and
    (.assets["install.sh"].sha256 | test("^[0-9a-f]{64}$")) and
    (.assets["arc-node"].blake2b_256 | test("^[0-9a-f]{64}$")) and
    (.assets["arc-node"].sha256 | test("^[0-9a-f]{64}$")) and
    (.assets["install.sh"].fingerprint | test("^[0-9a-f]{4}( [0-9a-f]{4}){3}$")) and
    (.assets["arc-node"].fingerprint | test("^[0-9a-f]{4}( [0-9a-f]{4}){3}$"))
  ' "${out_a}/checksums.json" >/dev/null
  grep -F "install.sh" "${out_a}/FINGERPRINT" >/dev/null
  cmp -s "${out_a}/FINGERPRINT" "${out_b}/FINGERPRINT"

  (
    cd "$out_a"
    b2sum -l 256 -c BLAKE2BSUMS >/dev/null
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum -c SHA256SUMS >/dev/null
    else
      shasum -a 256 -c SHA256SUMS >/dev/null
    fi
  )
}

@test "bundle.sh: standalone dist/install.sh and dist/arc-node work isolated and via stdin pipe" {
  local dist_dir="${TEST_TMP}/dist-iso"
  local iso_run="${TEST_TMP}/iso-run"
  local install_dir="${TEST_TMP}/iso-node"

  bash "${REPO_ROOT}/scripts/bundle.sh" --out "$dist_dir" --version "1.0.0"
  mkdir -p "$iso_run"
  cp "${dist_dir}/install.sh" "${iso_run}/install.sh"
  cp "${dist_dir}/arc-node" "${iso_run}/arc-node"

  # 1. Stdin pipe (mirrors curl ... | bash) dry-run
  run bash -s -- --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --worker pipe-rig < "${iso_run}/install.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Dry run completed cleanly"* ]]
  [[ "$output" == *"Hash Security Fingerprint"* ]]
  [[ "$output" == *"unavailable (this session was piped from stdin)"* ]]

  # 2. Isolated file execution installing embedded pools.json, arc-node, and lib/*.sh
  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    run bash "${iso_run}/install.sh" --non-interactive --no-launch --no-browser \
      --pool-mode solo --config-dir "$install_dir" --address "$VALID_P2WPKH" --worker iso-rig
  [ "$status" -eq 0 ]
  [ "$(file_mode "${install_dir}/config/pools.json")" = "600" ]
  [ "$(file_mode "${install_dir}/bin/arc-node")" = "755" ]
  [ "$(file_mode "${install_dir}/lib/status_push.sh")" = "600" ]
  cmp -s "${REPO_ROOT}/config/pools.json" "${install_dir}/config/pools.json"
  cmp -s "${REPO_ROOT}/bin/arc-node" "${install_dir}/bin/arc-node"
  cmp -s "${REPO_ROOT}/lib/checksums.sh" "${install_dir}/lib/checksums.sh"

  # 3. Standalone bundled dist/arc-node runs with zero adjacent lib/ directory
  run "${iso_run}/arc-node" --config-dir "$install_dir" status
  [ "$status" -eq 0 ]
  [[ "$output" == *"iso-rig"* ]]

  run "${iso_run}/arc-node" --config-dir "$install_dir" rental-card
  [ "$status" -eq 0 ]
  [[ "$output" == *"MININGRIGRENTALS"* ]]

  # 4. Bundled install.sh reads embedded pools.json field without jq (pure-awk fallback)
  run bash -c '
    set -euo pipefail
    EMPTY_BIN="$(mktemp -d)"
    trap "rm -rf \"$EMPTY_BIN\"" EXIT
    PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$1" --dry-run --non-interactive \
      --address "$2" --worker nojq-rig
  ' _ "${iso_run}/install.sh" "$VALID_P2WPKH"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Dry run completed cleanly"* ]]
}

@test "security audit: rejects leading-dash/unbracketed-IPv6 hosts, strips CGNAT/IPv6-mapped IPs, validates dashboard opener URL" {
  source "${REPO_ROOT}/lib/tunnel.sh"
  source "${REPO_ROOT}/lib/status_push.sh"

  # 1. Host option injection and unbracketed IPv6 rejected
  if _arc_tun_is_valid_host "-e"; then return 1; fi
  if _arc_tun_is_valid_host "--proxy"; then return 1; fi
  if _arc_tun_is_valid_host "2001:db8::1"; then return 1; fi
  _arc_tun_is_valid_host "[2001:db8::1]"
  _arc_tun_is_valid_host "ingress.arcxbt.com"

  # 2. CGNAT (100.64.0.0/10), 0.0.0.0/8, IPv4-mapped IPv6 stripped; public fc*/fd* hostnames allowed
  _arc_tun_is_private_host "100.64.1.2"
  _arc_tun_is_private_host "100.127.255.254"
  _arc_tun_is_private_host "0.1.2.3"
  _arc_tun_is_private_host "[::ffff:127.0.0.1]"
  _arc_sp_is_private_or_local_host "100.64.1.2"
  _arc_sp_is_private_or_local_host "[::ffff:10.0.0.1]"
  if _arc_sp_is_private_or_local_host "fcc.gov"; then return 1; fi
  if _arc_tun_is_private_host "fdn.example.com"; then return 1; fi

  # 3. arc_open_dashboard_url rejects non-HTTPS schemes and malformed pair codes
  run env ARC_DRY_RUN=true bash -c 'source "$1"; arc_open_dashboard_url "ARC-7K2M" "file:///Applications/Calc.app" "false"' _ "${REPO_ROOT}/lib/status_push.sh"
  [ "$status" -ne 0 ]
  run env ARC_DRY_RUN=true bash -c 'source "$1"; arc_open_dashboard_url "ARC-7K2M" "http://evil.example" "false"' _ "${REPO_ROOT}/lib/status_push.sh"
  [ "$status" -ne 0 ]
  run env ARC_DRY_RUN=true bash -c 'source "$1"; arc_open_dashboard_url "evil&x=1" "https://pool.arcxbt.com" "false"' _ "${REPO_ROOT}/lib/status_push.sh"
  [ "$status" -ne 0 ]
  run env ARC_DRY_RUN=true bash -c 'source "$1"; arc_open_dashboard_url "ARC-7K2M" "https://pool.arcxbt.com" "false"' _ "${REPO_ROOT}/lib/status_push.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "https://pool.arcxbt.com/my-node?code=ARC-7K2M" ]
}

@test "arc-node status --json: emits ADR-010 schema_version 1 in paired & --no-telemetry modes with zero secrets/paths" {
  local paired_dir="${BATS_TEST_TMPDIR}/status-json-paired"
  local notel_dir="${BATS_TEST_TMPDIR}/status-json-notel"
  local empty_dir="${BATS_TEST_TMPDIR}/status-json-empty"
  mkdir -p "$empty_dir"

  # 1. Paired solo install (services stopped -> status --json must still exit 0)
  run bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser \
    --pool-mode solo \
    --address "$VALID_P2WPKH" \
    --worker json-paired \
    --config-dir "$paired_dir"
  [ "$status" -eq 0 ]

  local tok
  tok="$(awk -F= '/^ARC_NODE_STATUS_TOKEN=/{gsub(/^'\''|'\''$/,"",$2); print $2}' "${paired_dir}/config/state.env")"
  local admin_pw
  admin_pw="$(jq -r '.api.admin_password' "${paired_dir}/config/datum_gateway_config.json")"

  run "${REPO_ROOT}/bin/arc-node" --config-dir "$paired_dir" status --json
  [ "$status" -eq 0 ]

  printf '%s' "$output" | jq -e --arg addr "$VALID_P2WPKH" '
    .schema_version == 1 and
    (.pair_code | type == "string" and test("^ARC-[A-Z0-9]{4}$")) and
    .telemetry_enabled == true and
    .miner_address == $addr and
    .address_type == "p2wpkh" and
    .worker_name == "json-paired" and
    .node.running == false and
    .gateway.running == false and
    .services.knots == "stopped" and
    .services.gateway == "stopped" and
    (.services.tunnel | type == "string") and
    .error_code == "KNOTS_OFFLINE"
  ' >/dev/null

  # Strict zero-secret & zero-filesystem-path hygiene
  if grep -Fq "$tok" <<< "$output"; then return 1; fi
  if grep -Fq "$admin_pw" <<< "$output"; then return 1; fi
  if grep -Fq "$paired_dir" <<< "$output"; then return 1; fi
  if grep -Fq ".cookie" <<< "$output"; then return 1; fi

  # 2. --no-telemetry offline mode: pair_code == null and telemetry_enabled == false
  run bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser --no-telemetry \
    --pool-mode solo --tunnel none \
    --address "$VALID_P2TR" \
    --worker json-offline \
    --config-dir "$notel_dir"
  [ "$status" -eq 0 ]

  run "${REPO_ROOT}/bin/arc-node" --config-dir "$notel_dir" status --json
  [ "$status" -eq 0 ]

  printf '%s' "$output" | jq -e --arg addr "$VALID_P2TR" '
    .schema_version == 1 and
    .pair_code == null and
    .telemetry_enabled == false and
    .miner_address == $addr and
    .address_type == "p2tr" and
    .services.tunnel == "disabled"
  ' >/dev/null

  # 3. Missing state.env exits 1
  run "${REPO_ROOT}/bin/arc-node" --config-dir "$empty_dir" status --json
  [ "$status" -eq 1 ]
}

@test "arc-node status --json: reports node.synced=true and progress_pct=100 when initialblockdownload is false" {
  local sync_dir="${BATS_TEST_TMPDIR}/status-json-synced"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    run bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser \
      --pool-mode solo \
      --address "$VALID_P2WPKH" \
      --worker synced-rig \
      --config-dir "$sync_dir"
  [ "$status" -eq 0 ]

  mkdir -p "${sync_dir}/knots"
  printf '__cookie__:dummy\n' > "${sync_dir}/knots/.cookie"

  cat > "${sync_dir}/bin/bitcoin-cli" <<'EOF_BCLI_SYNCED'
#!/usr/bin/env bash
printf '{"blocks":988258,"headers":988258,"verificationprogress":0.99998,"initialblockdownload":false}\n'
EOF_BCLI_SYNCED
  chmod 0755 "${sync_dir}/bin/bitcoin-cli"

  run "${REPO_ROOT}/bin/arc-node" --config-dir "$sync_dir" status --json
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e '
    .node.running == true and
    .node.synced == true and
    .node.progress_pct == 100 and
    .node.tip_height == 988258
  ' >/dev/null

  cat > "${sync_dir}/bin/bitcoin-cli" <<'EOF_BCLI_IBD'
#!/usr/bin/env bash
printf '{"blocks":988000,"headers":988258,"verificationprogress":0.9991,"initialblockdownload":true}\n'
EOF_BCLI_IBD
  chmod 0755 "${sync_dir}/bin/bitcoin-cli"

  run "${REPO_ROOT}/bin/arc-node" --config-dir "$sync_dir" status --json
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e '
    .node.running == true and
    .node.synced == false and
    .node.progress_pct == 99.9 and
    .node.tip_height == 988000
  ' >/dev/null
}

@test "arc-node status --json & service.sh: exports solo mining telemetry and installs background watch plist" {
  local solo_dir="${BATS_TEST_TMPDIR}/solo-tel"
  local la_dir="${BATS_TEST_TMPDIR}/solo-la"
  local mock_curl="${BATS_TEST_TMPDIR}/mock-gw-curl"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 ARC_SERVICE_NO_ACTIVATE=1 \
  ARC_TEST_UNAME_S="Darwin" ARC_LAUNCHAGENTS_DIR="$la_dir" ARC_KNOTS_FAST_SYNC="true" \
    run bash "${REPO_ROOT}/install.sh" --non-interactive --no-browser \
      --pool-mode solo \
      --address "$VALID_P2WPKH" \
      --worker solo-live \
      --config-dir "$solo_dir"
  [ "$status" -eq 0 ]
  [ -f "${la_dir}/com.arcxbt.watch.plist" ]
  grep -Fq "com.arcxbt.watch" "${la_dir}/com.arcxbt.watch.plist"
  # Fast-sync omits Background/LowPriorityIO from knots plist
  if grep -Fq "LowPriorityIO" "${la_dir}/com.arcxbt.knots.plist"; then return 1; fi

  mkdir -p "${solo_dir}/knots"
  printf '__cookie__:dummy\n' > "${solo_dir}/knots/.cookie"
  cat > "${solo_dir}/bin/bitcoin-cli" <<'EOF_BCLI_LIVE'
#!/usr/bin/env bash
printf '{"blocks":988260,"headers":988260,"time":%s,"verificationprogress":1.0,"initialblockdownload":false}\n' "$(date -u +%s)"
EOF_BCLI_LIVE
  chmod 0755 "${solo_dir}/bin/bitcoin-cli"

  cat > "$mock_curl" <<'EOF_GW_CURL'
#!/usr/bin/env bash
printf '{"serving_templates":true,"handshake_at":"2026-12-30T12:00:00Z","last_job_at":"2026-12-30T12:05:00Z","accepted_shares_total":47,"rejected_stale_shares":2,"hashrate_ths_realtime":102.45,"last_share_age_sec":8}\n'
EOF_GW_CURL
  chmod 0755 "$mock_curl"

  ARC_TEST_CURL_BIN="$mock_curl" \
    run "${REPO_ROOT}/bin/arc-node" --config-dir "$solo_dir" status --json
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e '
    .node.synced == true and
    .node.progress_pct == 100 and
    (.node.tip_age_sec | type == "number" and . <= 60) and
    .gateway.running == true and
    .gateway.serving_templates == true and
    .mining.handshake_at == "2026-12-30T12:00:00Z" and
    .mining.last_job_at == "2026-12-30T12:05:00Z" and
    .mining.accepted_shares_total == 47 and
    .mining.rejected_stale_shares == 2 and
    .mining.hashrate_ths_realtime == 102.45 and
    .mining.last_share_age_sec == 8
  ' >/dev/null
}

@test "arc-node: set-tunnel parses host:port, tcp://, stratum+tcp://, warns on ngrok:23334, and writes 0600 state.env" {
  local st_dir="${TEST_TMP}/set-tunnel-explicit"
  local mock_curl="${TEST_TMP}/mock-curl-set-tunnel"
  local curl_log="${TEST_TMP}/set-tunnel-curl.log"

  cat > "$mock_curl" <<'EOF_MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${ARC_ST_CURL_LOG}"
exit 0
EOF_MOCK
  chmod +x "$mock_curl"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --config-dir "$st_dir" --address "$VALID_P2WPKH" --worker st-rig >/dev/null

  # Plain host:port
  run env ARC_TEST_CURL_BIN="$mock_curl" ARC_ST_CURL_LOG="$curl_log" \
    "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel "0.tcp.ngrok.io:27721"
  [ "$status" -eq 0 ]
  [ "$(file_mode "${st_dir}/config/state.env")" = "600" ]
  grep -Fq "ARC_TUNNEL_MODE='custom'" "${st_dir}/config/state.env"
  grep -Fq "ARC_TUNNEL_ENDPOINT='0.tcp.ngrok.io:27721'" "${st_dir}/config/state.env"
  [[ "$output" == *"/my-node?code=ARC-"* ]]
  grep -Fq '/api/node-status' "$curl_log"

  # tcp:// scheme stripped
  run env ARC_TEST_CURL_BIN="$mock_curl" ARC_ST_CURL_LOG="$curl_log" \
    "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel "tcp://2.tcp.ngrok.io:18442"
  [ "$status" -eq 0 ]
  grep -Fq "ARC_TUNNEL_ENDPOINT='2.tcp.ngrok.io:18442'" "${st_dir}/config/state.env"

  # stratum+tcp:// scheme stripped + warning on *.ngrok.io:23334
  run env ARC_TEST_CURL_BIN="$mock_curl" ARC_ST_CURL_LOG="$curl_log" \
    "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel "stratum+tcp://4.tcp.ngrok.io:23334"
  [ "$status" -eq 0 ]
  [[ "$output" == *"local Stratum port"* ]]
  grep -Fq "ARC_TUNNEL_ENDPOINT='4.tcp.ngrok.io:23334'" "${st_dir}/config/state.env"
}

@test "arc-node: set-tunnel rejects loopback, private, invalid hosts and out-of-range ports" {
  local st_dir="${TEST_TMP}/set-tunnel-invalid"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser --no-telemetry \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --config-dir "$st_dir" --address "$VALID_P2WPKH" --worker st-inv >/dev/null

  for bad_ep in \
    "127.0.0.1:27721" \
    "localhost:27721" \
    "192.168.1.50:27721" \
    "10.0.0.1:27721" \
    "100.64.0.1:27721" \
    "bad host:27721" \
    "0.tcp.ngrok.io:0" \
    "0.tcp.ngrok.io:65536" \
    "0.tcp.ngrok.io:abc" \
    "0.tcp.ngrok.io" \
    "http://0.tcp.ngrok.io:27721"
  do
    run "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel "$bad_ep"
    [ "$status" -ne 0 ]
  done
}

@test "arc-node: set-tunnel auto-detects from mocked 127.0.0.1:4040/api/tunnels and hints when offline" {
  local st_dir="${TEST_TMP}/set-tunnel-ngrok"
  local mock_curl="${TEST_TMP}/mock-curl-ngrok"
  local curl_log="${TEST_TMP}/ngrok-curl.log"

  cat > "$mock_curl" <<'EOF_MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${ARC_NGROK_CURL_LOG}"
case "$*" in
  *"http://127.0.0.1:4040/api/tunnels"*)
    if [ "${ARC_NGROK_OFFLINE:-false}" = "true" ]; then
      exit 7
    fi
    cat <<'JSON'
{"tunnels":[
  {"name":"other","proto":"tcp","public_url":"tcp://9.tcp.ngrok.io:11111","config":{"addr":"localhost:9000"}},
  {"name":"stratum","proto":"tcp","public_url":"tcp://6.tcp.ngrok.io:29876","config":{"addr":"localhost:23334"}}
]}
JSON
    exit 0
    ;;
  *"/api/node-status"*)
    exit 0
    ;;
esac
exit 0
EOF_MOCK
  chmod +x "$mock_curl"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --config-dir "$st_dir" --address "$VALID_P2WPKH" --worker st-ngrok >/dev/null

  # Offline ngrok prints clear 1-line hint
  run env ARC_TEST_CURL_BIN="$mock_curl" ARC_NGROK_CURL_LOG="$curl_log" ARC_NGROK_OFFLINE="true" \
    "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel
  [ "$status" -ne 0 ]
  [[ "$output" == *'No active ngrok TCP tunnel found. Run "ngrok tcp 23334" first, or pass "arc-node set-tunnel <host:port>".'* ]]

  # Online ngrok prefers tunnel targeting port 23334
  run env ARC_TEST_CURL_BIN="$mock_curl" ARC_NGROK_CURL_LOG="$curl_log" \
    "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel
  [ "$status" -eq 0 ]
  grep -Fq "ARC_TUNNEL_MODE='custom'" "${st_dir}/config/state.env"
  grep -Fq "ARC_TUNNEL_ENDPOINT='6.tcp.ngrok.io:29876'" "${st_dir}/config/state.env"
  [[ "$output" == *"/my-node?code=ARC-"* ]]
  grep -Fq '/api/node-status' "$curl_log"

  # Explicit --ngrok flag works identically
  run env ARC_TEST_CURL_BIN="$mock_curl" ARC_NGROK_CURL_LOG="$curl_log" \
    "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel --ngrok
  [ "$status" -eq 0 ]
  grep -Fq "ARC_TUNNEL_ENDPOINT='6.tcp.ngrok.io:29876'" "${st_dir}/config/state.env"
}

@test "arc-node: set-tunnel --clear resets tunnel mode and endpoint" {
  local st_dir="${TEST_TMP}/set-tunnel-clear"
  local mock_curl="${TEST_TMP}/mock-curl-clear"
  local curl_log="${TEST_TMP}/clear-curl.log"

  cat > "$mock_curl" <<'EOF_MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${ARC_CLEAR_CURL_LOG}"
exit 0
EOF_MOCK
  chmod +x "$mock_curl"

  ARC_SKIP_DOWNLOAD=1 ARC_SKIP_LOCAL_SYMLINK=1 \
    bash "${REPO_ROOT}/install.sh" --non-interactive --no-launch --no-browser \
      --pool-mode pool --pool-pubkey "$VALID_PUBKEY" \
      --tunnel custom --tunnel-endpoint "0.tcp.ngrok.io:27721" \
      --config-dir "$st_dir" --address "$VALID_P2WPKH" --worker st-clr >/dev/null

  grep -Fq "ARC_TUNNEL_ENDPOINT='0.tcp.ngrok.io:27721'" "${st_dir}/config/state.env"

  run env ARC_TEST_CURL_BIN="$mock_curl" ARC_CLEAR_CURL_LOG="$curl_log" \
    "${st_dir}/bin/arc-node" --config-dir "$st_dir" set-tunnel --clear
  [ "$status" -eq 0 ]
  [ "$(file_mode "${st_dir}/config/state.env")" = "600" ]
  grep -Fq "ARC_TUNNEL_MODE='none'" "${st_dir}/config/state.env"
  grep -Fq "ARC_TUNNEL_ENDPOINT=''" "${st_dir}/config/state.env"
  ! grep -Fq '0.tcp.ngrok.io:27721' "${st_dir}/config/state.env"
  grep -Fq '/api/node-status' "$curl_log"
}

@test "checksums: short Hash Security Fingerprint is derived from SHA-256" {
  local digest fp
  digest="5c1a8a4df75acde2f15accc4358c678c3597b0244206ba472774e10cf9e86115"
  fp="$(arc_short_fingerprint "$digest")"
  [ "$fp" = "5c1a 8a4d f75a cde2" ]

  run arc_short_fingerprint "not-a-digest"
  [ "$status" -ne 0 ]
}

@test "install.sh: --print-fingerprint prints SHA-256 and short fingerprint" {
  local sha fp
  sha="$(arc_sha256_file "${REPO_ROOT}/install.sh")"
  fp="$(arc_short_fingerprint "$sha")"

  run bash "${REPO_ROOT}/install.sh" --print-fingerprint
  [ "$status" -eq 0 ]
  [[ "$output" == *"Hash Security Fingerprint"* ]]
  [[ "$output" == *"$fp"* ]]
  [[ "$output" == *"$sha"* ]]
}

@test "install.sh: dry-run prints Hash Security Fingerprint and pinned upstream fingerprints" {
  run bash "${REPO_ROOT}/install.sh" --dry-run --non-interactive \
    --address "$VALID_P2WPKH" --worker fp-rig
  [ "$status" -eq 0 ]
  [[ "$output" == *"Hash Security Fingerprint"* ]]
  [[ "$output" == *"fingerprint"* ]]
  [[ "$output" == *"5c1a8a4df75acde2f15accc4358c678c3597b0244206ba472774e10cf9e86115"* || "$output" == *"4c67f1139b668fc3b98e339dd16112c636b2c0f42c2294b98fb92d1d27943e24"* || "$output" == *"43fc171bba9b54944b69790ea77bb81b4214ec1f8b54862dd927a380fbcb9d57"* || "$output" == *"ec968672b3733751c09f3805987bd1962a4a033737d4d9334328f77298b5d7b0"* ]]
}

@test "checksums: SHA-256 mismatch fails loudly and does not install" {
  local pkg_root="${TEST_TMP}/pkg-mismatch/nested/bin"
  local archive="${TEST_TMP}/mismatch.tar.gz"
  local dest="${TEST_TMP}/mismatch-installed"
  mkdir -p "$pkg_root"
  printf '#!/usr/bin/env bash\necho "ratum-gateway 0.1.74"\n' > "${pkg_root}/ratum-gateway"
  chmod 0755 "${pkg_root}/ratum-gateway"
  tar -czf "$archive" -C "${TEST_TMP}/pkg-mismatch" .

  local bad_sha
  bad_sha="$(awk 'BEGIN{for(i=0;i<64;i++) printf "0"}')"

  ARC_ALLOW_FILE_URL=1 run arc_download_and_verify "file://${archive}" "mismatch.tar.gz" "$bad_sha" "$dest" ratum-gateway
  [ "$status" -ne 0 ]
  [[ "$output" == *"SHA-256 MISMATCH"* ]]
  [[ "$output" == *"refusing to install"* ]]
  [[ "$output" == *"Aborting: checksum verification failed"* ]]
  [ ! -e "${dest}/ratum-gateway" ]
}

@test "record-asset.sh: records an extra artifact in SHA256SUMS, BLAKE2BSUMS, FINGERPRINT, and checksums.json" {
  local dist_dir="${TEST_TMP}/dist-record"
  bash "${REPO_ROOT}/scripts/bundle.sh" --out "$dist_dir" --version "1.0.0"
  printf 'fake-dmg-bytes\n' > "${dist_dir}/ArcNodeInstaller.dmg"

  bash "${REPO_ROOT}/scripts/record-asset.sh" --dir "$dist_dir" --file "${dist_dir}/ArcNodeInstaller.dmg"

  grep -E '^[0-9a-f]{64}  ArcNodeInstaller.dmg$' "${dist_dir}/SHA256SUMS"
  grep -E '^[0-9a-f]{64}  ArcNodeInstaller.dmg$' "${dist_dir}/BLAKE2BSUMS"
  grep -F "ArcNodeInstaller.dmg" "${dist_dir}/FINGERPRINT"
  jq -e '.assets["ArcNodeInstaller.dmg"].sha256 | test("^[0-9a-f]{64}$")' "${dist_dir}/checksums.json" >/dev/null

  (
    cd "$dist_dir"
    b2sum -l 256 -c BLAKE2BSUMS >/dev/null
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum -c SHA256SUMS >/dev/null
    else
      shasum -a 256 -c SHA256SUMS >/dev/null
    fi
  )
}

@test "build-dmg.sh: refuses to run off macOS and documents ArcNodeInstaller.dmg" {
  run bash "${REPO_ROOT}/scripts/build-dmg.sh" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"ArcNodeInstaller.dmg"* ]]

  if [ "$(uname -s)" != "Darwin" ]; then
    run bash "${REPO_ROOT}/scripts/build-dmg.sh" --install "${REPO_ROOT}/install.sh" --out "${TEST_TMP}/ArcNodeInstaller.dmg"
    [ "$status" -ne 0 ]
    [[ "$output" == *"requires macOS"* ]]
  fi
}

@test "build-dmg.sh: ships a Mac app that starts the install script in Terminal" {
  grep -F 'Arc Node Installer.app' "${REPO_ROOT}/scripts/build-dmg.sh" >/dev/null
  grep -F 'Contents/Resources/install.sh' "${REPO_ROOT}/scripts/build-dmg.sh" >/dev/null
  grep -F 'tell application "Terminal"' "${REPO_ROOT}/scripts/build-dmg.sh" >/dev/null
  grep -F '/bin/bash ./install.sh --template-preset arc-standard' "${REPO_ROOT}/scripts/build-dmg.sh" >/dev/null
  grep -F 'downloads and verifies Bitcoin Knots' "${REPO_ROOT}/scripts/build-dmg.sh" >/dev/null
  grep -F 'CFBundleIconFile' "${REPO_ROOT}/scripts/build-dmg.sh" >/dev/null
  grep -F '.VolumeIcon.icns' "${REPO_ROOT}/scripts/build-dmg.sh" >/dev/null
  test -f "${REPO_ROOT}/assets/app-icon-orange-512-transparent.png"
}

@test "make-app-icon.sh: refuses to run off macOS" {
  run bash "${REPO_ROOT}/scripts/make-app-icon.sh" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"AppIcon.icns"* ]]

  if [ "$(uname -s)" != "Darwin" ]; then
    run bash "${REPO_ROOT}/scripts/make-app-icon.sh" \
      --png "${REPO_ROOT}/assets/app-icon-orange-512-transparent.png" \
      --out "${TEST_TMP}/AppIcon.icns"
    [ "$status" -ne 0 ]
    [[ "$output" == *"requires macOS"* ]]
  fi
}

@test "pools.json: launch-month schedule is mirrored and the summary names post-launch fees" {
  jq -e '
    .profiles.arc_primary.pool_url == "https://pool.arcxbt.com" and
    .profiles.arc_primary.launch_date == "2027-01-01" and
    .profiles.arc_primary.launch_month_days == 30 and
    .profiles.arc_primary.datum_launch_fee_bps == 0 and
    .profiles.arc_primary.datum_standard_fee_bps == 100 and
    .profiles.arc_primary.stratum_launch_fee_bps == 100 and
    .profiles.arc_primary.stratum_standard_fee_bps == 150
  ' "${REPO_ROOT}/config/pools.json" >/dev/null
  SCRIPT_DIR="${REPO_ROOT}"
  ARC_TEST_UTC_TODAY="2027-01-15" run arc_datum_fee_phrase pool
  [ "$status" -eq 0 ]
  [[ "$output" == *"Launch month: 0.00% DATUM (from 2027-01-01, 30 days)"* ]]
  [[ "$output" == *"after launch month 1.00% DATUM"* ]]
  [[ "$output" == *"hosted Stratum 1.00% now, 1.50% after"* ]]

  ARC_TEST_UTC_TODAY="2027-02-01" run arc_datum_fee_phrase pool
  [ "$status" -eq 0 ]
  [[ "$output" == *"1.00% DATUM pool fee"* ]]
  [[ "$output" == *"hosted Stratum 1.50%"* ]]
}

@test "build-dmg.sh: refuses an output path that does not end in .dmg" {
  run bash "${REPO_ROOT}/scripts/build-dmg.sh" --install "${REPO_ROOT}/install.sh" --out "${TEST_TMP}/ArcNodeInstaller"
  [ "$status" -ne 0 ]
  [[ "$output" == *".dmg"* ]]
}



