# AGENTS.md — Coding Agent Contract (`johanf11/arc-node-installer`)

Read this file together with [`docs/DESIGN_AND_ARCHITECTURE.md`](docs/DESIGN_AND_ARCHITECTURE.md) and [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) before modifying code in this repository.

## Repository Scope

- **This repository (`johanf11/arc-node-installer`)** is **Layer 1 (Public · MIT Core Engine)**: it owns the standalone open-source terminal installer (`install.sh`), `arc-node` CLI, modular shell libraries (`lib/*.sh`), pool & gateway config templates (`config/*`), test suite (`tests/*`), and Phase 2 native CLI/server packages.
- **Layer 2 (Public · MIT Community GUI)** will live in a separate repo (`johanf11/arc-node-gui`, Tauri desktop wrapper + optional local `127.0.0.1:7153` UI) consuming `arc-node status --json` (`ADR-010`).
- **Do NOT add proprietary ArcXBT Cloud SaaS, Arc Hash Index, backend pool server, Terraform, or Vercel dashboard code here.** Those belong to Layer 3 (private/commercial ArcXBT repos / `johanf11/Arc_Mining_MVP`).

## Hard Protocol & Consensus Invariants

1. **Proof-of-Work**: XBT (Bitcoin BLAKE2b / BTCB2) uses **Blake2b-256** (164-byte v2 header). Upstream SHA-256 Bitcoin Core/Knots and `ghcr.io/ocean-xyz/datum_gateway` images are incompatible and MUST NEVER be referenced.
2. **Pinned Runtime Downloads (Default)**:
   - **Bitcoin Knots `29.4.3.knots20260508`** (`https://bitcoinknots.org/files/29.x/29.4.3.knots20260508/`):
     - `arm64-apple-darwin.tar.gz`: `5c1a8a4df75acde2f15accc4358c678c3597b0244206ba472774e10cf9e86115`
     - `x86_64-apple-darwin.tar.gz`: `43fc171bba9b54944b69790ea77bb81b4214ec1f8b54862dd927a380fbcb9d57`
     - `x86_64-linux-gnu.tar.gz`: `4c67f1139b668fc3b98e339dd16112c636b2c0f42c2294b98fb92d1d27943e24`
     - `aarch64-linux-gnu.tar.gz`: `ec968672b3733751c09f3805987bd1962a4a033737d4d9334328f77298b5d7b0`
     - `win64-pgpverifiable.zip` (Phase 2): `3035ee70d108f6ff7fa76b99df9e261181da34a471b30946cf5a1e5e504ec709`
   - **`iohzrd/ratum` `v0.1.74` (`ratum-gateway`, AGPL-3.0 upstream)** (`https://github.com/iohzrd/ratum/releases/download/v0.1.74/`):
     - `aarch64-macos.tar.gz`: `147da6b714159f65bc201c635f6429e7cae51fc3c08b5f184378baa0763ac8e7`
     - `x86_64-macos.tar.gz`: `078696066543998682533bad698e5a17466cbe5c4f8c4fdb14281f90a634d7dd`
     - `x86_64-linux-musl.tar.gz`: `e55e92502fba17923023dd9550c8fa601d1680b4fc233035465765587eb71c15`
     - `aarch64-linux-musl.tar.gz`: `281b3b111ac6958530cad507fb3b6ef6d61621bf68225778a1d6c4d776d45d98`
     - `x86_64-windows.zip` (Phase 2): `778298af64a7f3a3c293079cbbe2db06255ef86f5be484dc88d4fc635e25fb10`
3. **Node Config Rules (`bitcoin.conf`)**: Always set `blockmaxweight=785000`, `blockreservedweight=66000`, `rpcbind=127.0.0.1`, `rpcallowip=127.0.0.1`, `rpcport=8332`. Never emit `txindex=1` when `prune > 0`.
4. **Gateway Config Rules (`datum_gateway_config.json`)**: Match `iohzrd/ratum` `gateway/src/config.rs` verbatim (`bitcoind`, `stratum`, `mining`, `datum`, `api`, `logger`). Never generate `gateway.toml`. Bind `api.listen_addr` (`7152`) and `api.miner_listen_addr` (`8000`) strictly to `127.0.0.1`. Set `stratum.require_address_username: true`.
5. **Coinbase Maturity Period**: `25,920` blocks (`~180.0` days nominal at `10.0 min` spacing / `~194.4` days at `10.8 min` observed) active from block `979,919` under Knots `29.4.3+`.
6. **Pool Defaults**: Primary endpoint `datum.arcxbt.com:23335`, dashboard `https://pool-server.vercel.app`, flat pool fee `0.5%` (`50 bps`), optional zero-fork `0.5%` `~charity` split via `stratum.username_modifiers`. Refuse live pooled launch if `datum.pool_pubkey` is still `REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY`.
7. **Spot-Hash & Hardware Accuracy**: Reference **MiningRigRentals (`Blake2B`)**, **TideHash**, and **RouteHash** and Sia-family Blake2b ASICs over `stratum+tcp://`. Never instruct users to point SHA-256 miners (Bitaxe, Antminer S19/S21) or NiceHash at XBT.

## Security & Shell Compatibility Rules

- **Zero-Key Guarantee**: Accept only public Bitcoin BLAKE2b mainnet addresses (`bc1q...` Bech32, `bc1p...` Bech32m, `1...` P2PKH, `3...` P2SH) with full checksum verification (`--allow-legacy-xbt-prefix` for mock tests only). Reject WIF, `xprv`/`yprv`/`zprv`/`tprv`, 64-hex private keys, and seed phrases **without echoing or logging** the input.
- **No Unnecessary Privilege**: `--mode local` runs unprivileged in `$HOME/.arcxbt/` (`0700` dirs, `0600` configs). Only `--mode vps` requires root.
- **Verify Before Extract**: Stage downloads in `mktemp -d` and validate checksums before unpacking or installing. ArcXBT releases publish **`BLAKE2b-256` (`BLAKE2BSUMS`, `blake2b_256` in `checksums.json`) as the primary release integrity checksum** for `dist/install.sh` and companion web UIs (`arcxbt.ai.studio`, `pool-server.vercel.app`); **`SHA-256` (`SHA256SUMS`, `sha256` in `checksums.json`) is strictly secondary / under the hood** for verifying upstream Knots/`ratum` publisher manifests and stock macOS hosts lacking `b2sum`.
- **Bash 3.2+ Portable**: Target stock macOS `/bin/bash` (3.2.57). Avoid `declare -A`, `${var,,}` / `${var^^}` (use `tr '[:upper:]' '[:lower:]'`), `mapfile` / `readarray`, `|&`, `sed -i`, `readlink -f`, and `grep -P`. Never expand potentially empty arrays directly under `set -u` (use `"${arr[@]+"${arr[@]}"}"`).
- **Paired Status Heartbeat (`ADR-009` — `--no-telemetry` & Zero-Secret Payload)**: When enabled (default unless `--no-telemetry`), `lib/status_push.sh` pushes strictly allowlisted, non-sensitive JSON status (`pair_code`, public `miner_address`, `worker_name`, Knots sync state, gateway connected flag, Stratum endpoint/tier, error code, `updated_at`) outbound over HTTPS (`--proto '=https' --proto-redir '=https'`) with a random `0600` bearer token (`ARC_NODE_STATUS_TOKEN`). NEVER send private keys, `.cookie`, `api.admin_password`, `bitcoin.conf`, local file paths, wallet balances, or unconsented LAN IPs. Disable browser auto-open under `--dry-run`, `--non-interactive`, or `--no-browser`.
- **Open-Core GUI Contract & AGPL-3.0 Firewall (`ADR-010`)**: `arc-node status --json` MUST emit canonical `schema_version: 1` zero-secret JSON (pure-`awk`, zero `python3`, shared allowlist with `ADR-009`; `pair_code: null` and `telemetry_enabled: false` when `--no-telemetry` or unpaired). All GUIs and orchestrators (both open-source `johanf11/arc-node-gui` and proprietary ArcXBT commercial apps/SaaS) MUST invoke unmodified upstream `ratum-gateway` strictly as an external binary via `datum_gateway_config.json` and loopback HTTP (`127.0.0.1:7152`/`8000`) to preserve the MIT / AGPL-3.0 / Proprietary firewall.

## Apple Silicon M4 macOS (`arm64`) Invariants

1. **Zero Xcode CLT `python3` Popup**: Never blindly invoke `/usr/bin/python3` on macOS (fresh Macs without Xcode Command Line Tools show a blocking GUI install prompt). Implement Bech32 (BIP-173), Bech32m (BIP-350), and Base58Check (`1...`/`3...`) in preinstalled POSIX tools (`awk`, `openssl`, `xxd`, `bc`/`shasum`), OR guard `python3` behind `xcode-select -p >/dev/null 2>&1` with a pure-POSIX fallback.
2. **BSD vs GNU Tool Parity**: Extract archives with `bsdtar`-safe logic (unpack to temp dir and locate binaries — never GNU `tar --wildcards`). Use `shasum -a 256` (macOS) / `sha256sum` (Linux), `sysctl -n hw.ncpu`, `sysctl -n hw.memsize`, and `sysctl -n machdep.cpu.brand_string` (never `nproc` / `/proc/meminfo` on macOS), `df -Pk "$HOME"`, `pmset -g batt`, `mktemp -d "${TMPDIR:-/tmp}/arcxbt.XXXXXX"`, and `curl --max-time` (no GNU `timeout` on macOS).
3. **Code Signing & Quarantine (`arm64`)**: Strip `com.apple.quarantine` via `xattr -dr com.apple.quarantine` when present, verify extracted `arm64` binaries execute `--version`, and ad-hoc sign with `codesign --force --sign -` only if unsigned/invalid so M4 macOS never terminates `ratum-gateway` with `SIGKILL (Code Signature Invalid)`.
4. **`zsh` PATH Integration**: macOS defaults to `zsh`; add or offer PATH wiring for `$HOME/.arcxbt/bin` (and `$HOME/.local/bin`) in `~/.zshrc` / `~/.zprofile` (plus `~/.bashrc` on Linux).
5. **M4 Thermal / Efficiency-Core Scheduling**: Set `<key>ProcessType</key><string>Background</string>` and `<key>LowPriorityIO</key><true/>` in `com.arcxbt.knots.plist` so pruned node syncing stays quiet on M4 Efficiency cores.


## Terminology Guardrails (`DESIGN.md` v2.0.0)

Use canonical terms in all user-facing CLI output, prompts, and docs: `XBT`/`Bitcoin`, `Dedicated Cloud Node`/`Single-Tenant Cloud Instance`, `Block Template Sovereignty`, `Coinbase Maturity Period`, `Transaction Processing Fee`, `Sovereign Hashrate`.

## Verification Commands

```bash
shellcheck -S warning install.sh bin/arc-node lib/*.sh scripts/*.sh tests/*.sh
bats tests/install.bats tests/release.bats
jq . config/pools.json config/datum_gateway_config.example.json
bash tests/verify_config.sh
bash scripts/bundle.sh && (cd dist && b2sum -l 256 -c BLAKE2BSUMS && sha256sum -c SHA256SUMS)
# macOS DMG (Release + macos-latest CI): bash scripts/build-dmg.sh --install dist/install.sh --out dist/ArcNodeInstaller.dmg --sums-dir dist
# Official release: bash scripts/release-next.sh --dry-run && bash scripts/release-next.sh
# Post-release check: bash scripts/verify-release.sh
```

Release workflow: [`docs/RELEASE.md`](docs/RELEASE.md) and [`.agents/skills/arc-node-installer-release/SKILL.md`](.agents/skills/arc-node-installer-release/SKILL.md).
