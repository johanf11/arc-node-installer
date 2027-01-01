---
title: Arc Node Installer — Design & Architecture Specification
version: 1.0.0
status: canonical-mvp-spec
repository: https://github.com/johanf11/arc-node-installer
license: MIT (runtime binaries retain upstream MIT / AGPL-3.0)
audience: Engineering Teams, Security Auditors, AI Coding Agents (Antigravity, Claude Code, Cursor, Codex, Gemini, Google AI Studio)
last_updated: 2026-12-26
---

# Arc Node Installer — Design & Architecture Specification (`v1.0.0`)

> **Multi-Agent Readiness Note:** This document is a standalone, self-contained engineering specification for [`johanf11/arc-node-installer`](https://github.com/johanf11/arc-node-installer). Pair it with [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) (`docs/IMPLEMENTATION_PLAN.md` in-repo) and `AGENTS.md` when delegating implementation to any human engineer or AI coding agent.

---

## 1. Executive Summary & Architecture Decision Records

### 1.1 Product Vision

**`johanf11/arc-node-installer`** is an open-source, single-command terminal installer (`install.sh`) and node management CLI (`arc-node`) enabling non-technical miners to deploy a **sovereign, pruned Bitcoin Knots `29.4.3+` (Blake2b) node** and a local **`ratum-gateway`** (DATUM client) pointing to **Arc Mining Pool** in under 5 minutes.

A user with zero prior experience running Bitcoin nodes or editing configuration files can:
1. Run one copy-paste terminal command from [`https://pool.arcxbt.com`](https://pool.arcxbt.com) or [`https://arcxbt.ai.studio`](https://arcxbt.ai.studio).
2. Answer at most **five plain-English prompts** (public payout address, worker name, hash source, hash size preset, and NAT bridge preference for spot hash).
3. Pass an automated **Pre-Spend Flight Check** before purchasing any external hashrate.
4. Receive a ready-to-paste **Spot Hash Order Card** for MiningRigRentals (`Blake2B`), TideHash, or a local Blake2b ASIC.
5. Watch live accepted Blake2b shares appear on the **Vercel pool dashboard** (`https://pool.arcxbt.com/?miner=<ADDR>`) and inside `arc-node watch`.

### 1.2 Resolved Architecture Decision Records (`ADR-001` – `ADR-010`)

Every decision below is unified across `johanf11/arc-node-installer`, downstream integration docs, and config schemas.

| ADR | Decision | Selected Standard (`v1.0.0`) | Rationale |
| :--- | :--- | :--- | :--- |
| **ADR-001** | **Repository Separation & Licensing** | Dedicated public repo `johanf11/arc-node-installer` under **MIT** license (`THIRD_PARTY_NOTICES.md` attributes upstream Knots MIT & `iohzrd/ratum` AGPL-3.0). | Minimizes audit surface ("Verify, never trust"), isolates installer releases from private AWS/Terraform/Vercel backend code in `johanf11/Arc_Mining_MVP`, and keeps license boundaries clean. |
| **ADR-002** | **Canonical Distribution URL** | `curl -fsSL https://github.com/johanf11/arc-node-installer/releases/latest/download/install.sh \| bash` (plus optional branded `302` alias `https://get.arcxbt.com/install.sh`). | Immutable, auditable GitHub Release assets bundled with **`BLAKE2BSUMS` / `BLAKE2BSUMS.asc` (`BLAKE2b-256` primary)** and `checksums.json` (`blake2b_256` primary, `sha256` secondary fallback). Zero reliance on cloning a monorepo. |
| **ADR-003** | **Default Runtime** | **Native prebuilt, SHA-256-verified static binaries** (`bitcoind` + `ratum-gateway`) installed under `~/.arcxbt/bin/`. Optional `--build-from-source` (Cargo) and `--runtime docker` (Blake2b-only images). | Eliminates Docker Desktop, Rust, and C++ compiler prerequisites for novice macOS/Linux users while preserving reproducibility for auditors. |
| **ADR-004** | **Gateway Configuration Format** | Strictly **`datum_gateway_config.json`** passed via `ratum-gateway -c <path>`, matching `iohzrd/ratum` `v0.1.74` (`gateway/src/config.rs`). | Replaces incompatible custom `gateway.toml` and `arcxbt.ai.studio` JSON schemas with the exact byte-tested schema expected by `ratum-gateway`. |
| **ADR-005** | **Pool Endpoint & Pubkey** | `datum.arcxbt.com:23335` (configured in `config/pools.json`, overridable via `--pool-host`, `--pool-port`, `--pool-pubkey`) + dashboard `https://pool.arcxbt.com`. Staging placeholder `REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY` enforced until AWS `ratum-prime` keypair is provisioned. | Unifies three conflicting endpoints (`pool.arcxbt.example:23335`, `datum.arcminingpool.com:3334`, `pool.arcxbt.net:8443`) into a single canonical target with explicit startup guard against unprovisioned keys. |
| **ADR-006** | **Pool Fee & Charity Split** | **Launch month: DATUM `0` bps, hosted Stratum `100` bps. After 30 days from `launch_date`: DATUM `100` bps, hosted Stratum `150` bps.** Schedule lives in `config/pools.json`. The **`0.5%` charity/dev split** stays optional, separate, and **off by default**, implemented via **Option 2: Zero-Fork Gateway-Side `~charity` modifier** (`stratum.username_modifiers` at `0.005` proportion) only when `--enable-charity-split` is passed. | Keeps launch on unmodified upstream `iohzrd/ratum` `v0.1.74` binaries while leaving the charity wallet as an explicit opt-in. |
| **ADR-007** | **Mainnet Address Validation** | Standard Bitcoin BLAKE2b / Knots `29.4.3+` mainnet addresses: **`bc1q...` (Bech32), `bc1p...` (Bech32m), `1...` (P2PKH), `3...` (P2SH)** with **full checksum verification**. Strict non-logging rejection of WIF private keys, `xprv`/`tprv`/`zprv`, 64-hex keys, and seed phrases. `--allow-legacy-xbt-prefix` reserved strictly for backward-compatible mock tests during `Arc_Mining_MVP` migration. | Real Knots `29.4.3.knots20260508` and `ratum-prime` reject `xbt1...` on mainnet with `BadUsername`. |
| **ADR-008** | **Spot-Hash Marketplaces & NAT Reachability** | Standardized on **MiningRigRentals (`Blake2B`), TideHash** and Sia-family Blake2b ASICs over `stratum+tcp://`. **3-tier reachability:** Tier 1 optional outbound Layer-4 TCP Stratum tunnel (`bore`/`frpc`) preserving 100% local template construction; Tier 2 LAN IP / router port-forward + external TCP probe; Tier 3 `--mode vps` public Stratum + UFW. | NiceHash has no Blake2b market; SHA-256 Bitaxe/Antminer S19/S21 cannot mine XBT; external rentals cannot reach `127.0.0.1` behind home NAT. |
| **ADR-009** | **Paired Vercel Status GUI & Zero-Terminal Desktop App** | **Stage 1 (MVP v1.0):** Outbound-only 15s status heartbeat (`lib/status_push.sh` + `arc-node link`) pairing the user's node to `https://pool.arcxbt.com/my-node?code=ARC-XXXX` (4 traffic-light indicators + Spot Hash Order Card, opt-out via `--no-telemetry`). **Stage 2 (v2.0):** Native **Tauri** desktop wrapper (signed M4 Mac `.dmg` + Windows `.msi`) reusing the exact 4-light UI + `arc-node` core. | HTTPS web apps cannot safely call `http://127.0.0.1:7152` directly due to browser mixed-content/CORS rules. Outbound pairing works in Safari, Chrome, and mobile with zero terminal reading after install and zero sensitive data exposure. |
| **ADR-010** | **Open-Core & Dual-GUI Distribution Architecture** | 3-layer split: **(1) Public MIT Core Engine** (`johanf11/arc-node-installer`), **(2) Public MIT Community GUI** (`johanf11/arc-node-gui` — lightweight Tauri desktop app + optional local-only `127.0.0.1:7153` UI, zero lock-in), and **(3) Proprietary ArcXBT Commercial Platform** (private — hosted `/my-node` portal, 1-click Single-Tenant Cloud Instances, Arc Hash Index, managed Stratum relay, optional branded Pro client). Both GUIs consume one shared zero-secret `arc-node status --json` (`schema_version: 1`) contract and treat unmodified upstream `ratum-gateway` (AGPL-3.0) strictly as an external binary over config files and loopback HTTP. | Maximizes community trust ("Verify, never trust") and grassroots adoption via an auditable, zero-lock-in open-source GUI while maintaining a legally clean MIT / AGPL-3.0 / Proprietary licensing firewall around ArcXBT's commercial SaaS and arbitrage layers. |

---

## 2. Pre-Build Discrepancy Audit (Reconciling All Sources)

Before implementation begins, engineering must treat the **Verified v1.0 Standard** column below as authoritative—superseding conflicting fragments found in earlier prototypes and docs:

| # | Area | `Arc_Mining_MVP` (Vercel Repo) | `arcxbt.ai.studio` (Live Wizard) | Spec V2 (Google Doc) | Verified Upstream Reality (`Knots 29.4.3` + `ratum v0.1.74`) | Canonical `johanf11/arc-node-installer` Standard |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **1** | **Node & Gateway Binaries** | Assumes `bitcoind` / `ratum-gateway` already in `PATH` | Pulls SHA-256 `lscr.io/linuxserver/bitcoin-knots:latest` + `ghcr.io/ocean-xyz/datum_gateway:latest` | Checksum-verified Knots `29.4.3+` + `ratum-gateway` | Upstream SHA-256 Knots/OCEAN fail with `invalid-pow`/`high-hash` | Download pinned **`29.4.3.knots20260508`** + **`iohzrd/ratum` `v0.1.74`** static archives with SHA-256 verification |
| **2** | **Node Consensus Flags** | `blockmaxweight=785000`, `rpcbind=127.0.0.1`, `prune=550` | Invented `pow=blake2b`, `blockmaxweight=3985000`, insecure `rpcbind=0.0.0.0` | `server=1`, `blockmaxweight=785000`, `rpcbind=127.0.0.1` | RDTS enforces 800,000 weight cap; `blockreservedweight=66000` recommended for pooled coinbase splits; `txindex=1` incompatible with `prune > 0` | `blockmaxweight=785000`, `blockreservedweight=66000`, `rpcbind=127.0.0.1`, `prune=5500`/`10000`/`0` (no `txindex` when pruned) |
| **3** | **Gateway Config Schema** | Invented `gateway.toml` (`[network]`, `[node_rpc]`) | Invented JSON (`chain`, `node`, `gateway`) | `gateway.toml` | `datum_gateway_config.json` via `-c` (`bitcoind`, `stratum`, `mining`, `datum`, `api`, `logger`) | Validated **`datum_gateway_config.json`** matching `iohzrd/ratum` `gateway/src/config.rs` |
| **4** | **Address Format** | `^xbt1[...]` regex only | `bc` and `xbt` HRPs | `xbt1...` regex | Bitcoin mainnet formats (`bc1q`, `bc1p`, `1`, `3`); `ratum-prime` rejects `xbt1...` | Full checksum validation for **`bc1q` / `bc1p` / `1` / `3`** (`--allow-legacy-xbt-prefix` for mock tests only) |
| **5** | **Hash Marketplaces & Hardware** | Lists NiceHash, AxeOS/Bitaxe | Lists generic GPU/ASIC, `datum+tcp://` URI | Lists NiceHash + MiningRigRentals | NiceHash lacks Blake2b; Bitaxe/S19/S21 are SHA-256; Blake2b ASICs speak **`stratum+tcp://`** | **MiningRigRentals (`Blake2B`), TideHash**, Goldshell SC series, Antminer A3, iBeLink BM-S3, `Blake2bCudaMiner` |
| **6** | **Spot-Hash NAT Access** | Points MRR to `127.0.0.1:23334` | Shows `datum+tcp://<YOUR-LOCAL-IP>:23334` | Mentions tunnel briefly | External rentals cannot connect to loopback or RFC1918 LAN IPs | Built-in **3-tier reachability** (outbound L4 TCP tunnel, LAN/port-forward + probe, `--mode vps`) |
| **7** | **Pool Host & Fee** | `pool.arcxbt.example:23335`, `0.5%` UI / `1.5%` backend | `datum.arcminingpool.com:3334`, `0.5%` | `1.5%` fee + `0.5%` charity | `ratum-prime` caps `--fee-bps` at `100` (`1.00%`) | **`datum.arcxbt.com:23335`**, launch month (`2027-01-01` to `2027-01-31`) **`0%` (`0 bps`)** DATUM / **`1.00%` (`100 bps`)** hosted Stratum, then **`1.00%` (`100 bps`)** DATUM / **`1.50%` (`150 bps`)** hosted Stratum; optional `0.5%` `~charity` modifier remains off by default |
| **8** | **Installer Delivery & Live Check** | Prints `./client-onboarding/connect-to-pool.sh` (requires clone); Vercel falls back to prototype mode | Downloads `arcxbt-v1.2.0-knots-datum.zip` with Docker scripts | Single script + `verify-flow.sh` + `AI-SETUP-PROMPT.md` | `ratum-prime` exposes `/stats.json` & `/block.json` on `--stats-listen` | Self-contained release asset `install.sh` + `arc-node verify`/`watch` querying Vercel `/api/stats?miner=<ADDR>` |

---

## 3. System Architecture

### 3.1 Component Topology

```mermaid
flowchart TD
    subgraph UserMachine["User Machine (macOS / Linux / WSL2 — ~/.arcxbt/)"]
        CLI["install.sh & arc-node CLI"]
        Knots["Bitcoin Knots 29.4.3.knots20260508 (Blake2b, Pruned 5.5-10 GB)"]
        Gateway["ratum-gateway v0.1.74 (datum_gateway_config.json)"]
        Tunnel["Optional Outbound L4 TCP Tunnel (bore / frpc)"]
        CLI -->|"Provisions & Monitors"| Knots
        CLI -->|"Configures & Monitors"| Gateway
        CLI -->|"Optional Bridge"| Tunnel
        Gateway -->|"Loopback JSON-RPC (127.0.0.1:8332, .cookie)"| Knots
        Knots -->|"blocknotify HTTP POST (127.0.0.1:7152/NOTIFY)"| Gateway
        Tunnel -->|"Forwards Raw Stratum TCP (127.0.0.1:23334)"| Gateway
    end

    subgraph HashSources["External & Local Blake2b Hash Sources"]
        Spot["Spot Hash (MiningRigRentals Blake2B / TideHash)"]
        ASIC["Local Blake2b ASIC (Goldshell SC / Antminer A3 / iBeLink BM-S3)"]
        GPU["Local GPU (Blake2bCudaMiner)"]
    end

    Spot -->|"stratum+tcp://host:port (via Relay or VPS)"| Tunnel
    ASIC -->|"stratum+tcp://LAN_IP:23334"| Gateway
    GPU -->|"stratum+tcp://127.0.0.1:23334"| Gateway

    subgraph ArcPool["Arc Mining Pool Backend (AWS EC2 — johanf11/Arc_Mining_MVP)"]
        Relay["Stateless L4 TCP Stratum Relay (ingress.arcxbt.com)"]
        Prime["ratum-prime Pool Server (TCP 23335, 100 bps fee)"]
        Adapter["db_logger.py Stats Adapter (GET /api/stats)"]
        Relay -.->|"Opaque TCP Only"| Tunnel
        Prime -->|"Loopback /stats.json & /block.json"| Adapter
    end

    Gateway -->|"Encrypted DATUM v3 (TCP 23335, pool_pubkey auth)"| Prime

    subgraph Dashboard["Public Telemetry Layer"]
        Vercel["Vercel Dashboard (https://pool.arcxbt.com)"]
    end

    Adapter -->|"HTTPS BFF Proxy (POOL_API_URL)"| Vercel
    CLI -->|"Live Share Verification (?miner=ADDR)"| Vercel
```

> **Trust Boundary Invariant:** Even when using the optional outbound L4 TCP relay (`ingress.arcxbt.com`), the relay forwards **opaque Stratum TCP frames only**. Block template construction, mempool transaction selection, and coinbase payout verification stay **100% inside the user's local Knots + `ratum-gateway` instance**.

### 3.2 Novice Spot-Hash Onboarding & Live Verification Sequence

```mermaid
sequenceDiagram
    actor User as Novice Miner
    participant Site as Vercel / arcxbt.ai.studio
    participant Script as install.sh / arc-node
    participant Knots as Local Knots 29.4.3+
    participant GW as Local ratum-gateway
    participant Pool as Arc Pool (ratum-prime)
    participant API as Vercel /api/stats

    User->>Site: Clicks "Download Shell Installer"
    Site-->>User: Copies curl 1-liner (+ SHA-256 verification hash)
    User->>Script: Runs install.sh (5 plain-English prompts)
    Script->>Script: Checksums address (bc1q/bc1p/1/3), rejects secrets
    Script->>Knots: Installs verified binary, writes bitcoin.conf (0600)
    Script->>GW: Installs verified binary, writes datum_gateway_config.json (0600)
    Script->>Knots: Starts daemon (launchd / systemd --user)
    Knots-->>Script: RPC 127.0.0.1:8332 healthy (getblockchaininfo)
    GW->>Pool: DATUM v3 handshake (TCP 23335 + pool_pubkey)
    Pool-->>GW: Connected & Ready (100 bps fee)
    Script->>GW: Stratum smoke test (mining.subscribe on 23334)
    Script-->>User: Prints Pre-Spend Check + Before-You-Rent Card + Order Details
    User->>GW: Pastes Spot Hash Order into MiningRigRentals (Blake2B)
    GW->>Pool: Forwards validated Blake2b shares over DATUM
    loop Every 10s (arc-node watch)
        Script->>API: GET /api/stats?miner=ADDR
        API-->>Script: Worker TH/s, valid/invalid shares, 25,920-blk maturity
    end
    Script-->>User: Prints confirmed status + clickable Vercel dashboard link
```

---

## 4. Novice UX Design Principles & Spot-Hash Economics Guardrails

### 4.1 Simple Design Principles
- **Zero Jargon at the Surface:** Never expose `getblocktemplate`, `blockreservedweight`, `vardiff_min`, `cookie_file`, or `extranonce` during guided prompts. Keep technical logs accessible via `arc-node logs` and `arc-node verify --verbose`.
- **Three-Input Mental Model:** Ask only (1) *Where should rewards go?*, (2) *Where is your hash coming from?*, and (3) *Roughly how much hash?*
- **Zero Heavy Prerequisites:** No Docker Desktop, no Homebrew required, no Rust toolchain, and no `sudo` in `--mode local`.
- **No Silent Failures Before Spend:** Never print the MiningRigRentals paste box until Stages 1–3 pass (Knots RPC responsive, DATUM pool `Connected & Ready`, Stratum endpoint reachable).
- **Accessible Terminal Output:** Clean step banners with optional ANSI styling that cleanly degrades when `NO_COLOR=1` or stdout is non-interactive.
- **Zero Lock-In Guarantee:** Pre-configured out of the box for Arc Mining Pool while bundling `config/pools.json` and `arc-node switch-pool <arc|convoy|solo|custom>` so operators can switch without recompiling.

### 4.2 Five-Step Interactive Terminal Wizard

1. **Welcome & Hardware Preflight (Automatic, ~2s):** Detects OS, CPU architecture, core count, RAM, free disk (`>= 12 GB` required for `5.5 GB` pruned laptop mode + binaries + margin), and battery/AC status. Prints plain-English hardware summary and `~/.arcxbt` install location.
2. **Step 1 — Public Receiving Address:** Explains XBT mainnet address formats (`bc1q...`, `bc1p...`, `1...`, `3...`) and warns never to paste regular BTC exchange deposit addresses, private keys, or seed phrases. Validates full checksum locally.
3. **Step 2 — Worker Nickname:** Defaults to sanitized hostname (e.g., `macbook-pro`), single keypress to accept.
4. **Step 3 — Hash Source Selection:**
   - `[1] Purchased Spot Hash (MiningRigRentals Blake2B / TideHash)` *(default for novices)*
   - `[2] Physical Blake2b ASIC on home network (Goldshell SC / Antminer A3 / iBeLink BM-S3)`
   - `[3] Local GPU / test miner on this computer`
   - `[4] Always-on Cloud Server / VPS (--mode vps)`
5. **Step 4 — Hash Size Preset (Auto-Calibrates Difficulty):**
   - `[1] Starter / Home GPU or Micro (< 10 TH/s)` → `vardiff_min: 4096` (`512` for local GPU/test only)
   - `[2] Small Spot Hash Rental (10 – 100 TH/s)` → `vardiff_min: 65536` (suggests `d=232830` for ~100 TH/s MRR rigs)
   - `[3] Medium Spot Hash Rental (100 – 600 TH/s)` → `vardiff_min: 262144`
   - `[4] Large Spot Hash Rental (600+ TH/s)` → `vardiff_min: 8388608`
6. **Step 5 — Spot-Hash Reachability (Shown only for Option `[1]`):**
   - `[1] Automatic Arc Stratum Bridge` *(outbound L4 TCP tunnel, zero router config — recommended)*
   - `[2] Router Port Forward / Custom Tunnel` *(prompts for public host:port + runs external TCP probe)*
   - `[3] Local-Only for Now` *(binds `127.0.0.1:23334` only)*

### 4.3 Spot Hash Order Card & "Before You Rent" Economics Guardrails

Per Spec V2 (`§1.2–1.3`), novices must see live or cached fallback economic benchmarks directly inside `install.sh` completion output and `arc-node rental-card` before placing any rental order:

| Economic Parameter | Baseline Reference (Cached Fallback) | Plain-English Novice Guidance |
| :--- | :--- | :--- |
| **Network Hashrate / Reward** | `~42.32 PH/s` · `3.125 – 3.133 XBT` | Baseline global difficulty & block subsidy + transaction processing fees. |
| **Intrinsic Network Yield** | `2,710 – 2,760 sats/TH/day` | Theoretical gross yield at 100% uptime and 0% fee (`10.0 min` nominal block spacing). |
| **Target Max Rental Bid (`<= +20%`)** | **`<= 3,252 – 3,312 sats/TH/day`** | **Hard guardrail.** Warn if marketplace asks (`~3,600 sats/TH/day`) exceed this ceiling after the **`3.00%` checkout fee** and **`74.57% – 90.00%` delivered efficiency**. |
| **Pool vs. Solo Variance (`100 TH/s`)** | `E[T] = (42,320 / 100) × 600 s ≈ 70.5 hrs` (`~2.9–3.2 days`) | Solo mining experiences high Poisson variance; Arc Mining Pool smooths variance across participants while preserving local block-template sovereignty. |
| **Coinbase Maturity Period** | **`25,920 blocks`** (`~180.0 days` nominal / `~194.4 days` at `10.8 min` observed) | Protocol rule active from block `979,919` under Bitcoin Knots `29.4.3+`. Newly mined rewards appear at your address immediately and become spendable after `25,920` confirmations. |

*(Sample output block rendered by `arc-node rental-card`:)*
```text
================================================================================
  ARC MINING POOL — YOUR SOVEREIGN NODE IS READY
================================================================================
  Node & Gateway     : Bitcoin Knots 29.4.3+ (Blake2b) · Local Templates ON
  Connected Pool     : Arc Mining Pool (datum.arcxbt.com:23335 · launch month 0% DATUM, then 1.00%)
  Payout Address     : bc1q... (non-custodial · zero private keys stored)
  Coinbase Maturity  : 25,920 blocks (~180d nominal / ~194d obs., from #979,919)

  BEFORE YOU RENT (Reference Benchmarks):
    Intrinsic Yield  : ~2,710-2,760 sats/TH/day  (baseline ~42.32 PH/s)
    Max Bid Ceiling  : <= 3,252-3,312 sats/TH/day (+20% cap; 3% fee, 75-90% eff.)
    Pool vs Solo     : At 100 TH/s, solo E[T] ~70.5h. Pooling smooths variance.

  --- COPY INTO MININGRIGRENTALS (Blake2B) / TIDEHASH / ASIC ---
    Pool Host  : <public-tunnel-or-lan-host>
    Port       : <assigned-port-or-23334>
    Workername : bc1q....my-macbook
    Password   : x    (or d=232830 for ~100 TH/s MRR rigs)
  ---------------------------------------------------------------------------

  LIVE VERIFICATION ON VERCEL DASHBOARD:
    https://pool.arcxbt.com/?miner=bc1q...
================================================================================
```

> **Optional Charity Proof-of-Concept Mode (`--enable-charity-split`, off by default):** Appends `~charity` to the displayed workername (e.g., `bc1q....my-macbook~charity`) and enables `stratum.username_modifiers.charity` (`0.005` = `0.5%`) in `datum_gateway_config.json`, using `ratum-gateway`'s native zero-fork split mechanism (ADR-006). The pool fee schedule (`config/pools.json`) stays separate whether or not this split is enabled.

### 4.4 Paired Vercel Status GUI Contract (`ADR-009` — 4-Light Novice Dashboard)

#### Why Outbound Pairing Beats Direct `localhost` Connections
A web app on `https://pool.arcxbt.com` **cannot reliably call `http://127.0.0.1:7152`** on a user's machine: Safari and Chrome block HTTPS → local HTTP mixed-content/CORS requests, and widening local CORS weakens security. Instead, `install.sh` / `arc-node` pushes non-sensitive status outbound over HTTPS to `POST https://pool.arcxbt.com/api/node-status` using an ephemeral random bearer token (`ARC_NODE_STATUS_TOKEN`, stored `0600` in `state.env`) paired to a short human-readable code (e.g., `ARC-7K2M`), and gives the user a single clickable URL (`https://pool.arcxbt.com/my-node?code=ARC-7K2M`) that works on **Safari, Chrome, Linux, and mobile phones**.

#### Four Traffic-Light Novice Indicators (`/my-node?code=ARC-XXXX`)

| Light | Component | Plain-English States Shown to Novice |
| :--- | :--- | :--- |
| **1. Sovereign Node** | Bitcoin Knots `29.4.3+` (Blake2b) | Amber: `Syncing XX% (quiet background mode)` → Green: `Synced · Block #...` → Red: `Stopped (copy restart command)` |
| **2. DATUM Gateway** | `ratum-gateway` ↔ Arc Mining Pool | Amber: `Connecting to Arc Pool...` → Green: `Connected · Block Template Sovereignty ON (0% launch month, then 1.00% fee)` → Red: `Disconnected` |
| **3. Ready for Hash** | Copyable **Spot Hash Order Card** | Green: One-click `[ COPY ]` pills for **Pool Host**, **Port**, **Workername** (`bc1q....worker`), **Password** (`d=232830` / `x`), **QR Code**, and **Before You Rent** max bid ceiling (`<= 3,252 sats/TH/day`) |
| **4. Live Pool Mining** | Arc Pool Backend (`/api/stats`) | Amber: `Waiting for your first share...` → Green: `Mining Active! XX.X TH/s · N valid shares (10m)` + **`25,920`-block (`~180d`) Coinbase Maturity Period** tracker |

#### Outbound Heartbeat JSON Schema (`POST /api/node-status`, 24h TTL)
Sent every `15s` when active (authenticated via `Authorization: Bearer <ARC_NODE_STATUS_TOKEN>` header, never in URL query strings; **24-hour TTL** server-side). This shares the canonical `schema_version: 1` zero-secret contract defined in `§4.5` (`arc-node status --json`):

```json
{
  "schema_version": 1,
  "pair_code": "ARC-7K2M",
  "miner_address": "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4",
  "worker_name": "m4-macbook",
  "node": {
    "running": true,
    "synced": false,
    "progress_pct": 64.2,
    "tip_height": 980120,
    "mode": "local",
    "knots_version": "29.4.3.knots20260508"
  },
  "gateway": {
    "running": true,
    "pool_connected": true,
    "pool_mode": "pool",
    "pool_host": "datum.arcxbt.com",
    "pool_port": 23335,
    "ratum_version": "0.1.74"
  },
  "stratum": {
    "ready": true,
    "reachability": "tunnel",
    "public_host": "ingress.arcxbt.com",
    "public_port": 31422,
    "hash_tier": "small",
    "password_hint": "d=232830"
  },
  "error_code": null,
  "updated_at": "2026-12-26T21:14:00Z"
}
```

#### Strict Privacy Boundary & Opt-Out
- **NEVER Sent (Hard Denylist):** private keys, seed phrases, `.cookie` contents, `api.admin_password`, `bitcoin.conf` contents, local filesystem paths (`/Users/...`, `/home/...`), wallet balances, or unconsented local LAN IPs (only send a public Stratum host/port when the user configured a tunnel or public VPS endpoint).
- **Opt-Out:** Passing `--no-telemetry` (or setting `ARC_TELEMETRY_DISABLED=true` in `state.env`) disables **all** outbound heartbeat calls completely; users can still inspect status locally via `arc-node status` or `http://127.0.0.1:7152`.
- **Browser Handoff:** `install.sh` prints the clickable URL and auto-opens the browser (`open` on macOS, `xdg-open` on Linux) **only** in interactive runs when `--dry-run`, `--non-interactive`, and `--no-browser` are not set. `arc-node link [--open]` reprints or reopens the link anytime.

### 4.5 Open-Core & Dual-GUI Architecture + `arc-node status --json` Contract (`ADR-010`)

#### Three-Layer Product & Repository Split

| Layer | Repository & License | Target Audience | Scope & Responsibilities |
| :--- | :--- | :--- | :--- |
| **Layer 1: Open-Source Core Engine** | `johanf11/arc-node-installer` (**Public · MIT**) | Technical miners, auditors, AI coding agents, power users | `install.sh`, `bin/arc-node`, `lib/*.sh`, `config/pools.json`, verified `BLAKE2BSUMS` releases, zero-lock-in `arc-node switch-pool <arc\|convoy\|solo\|custom>`, strict loopback binding, `--no-telemetry` local-only mode. Stays pure POSIX / Bash 3.2 with zero Node/Rust build bloat. |
| **Layer 2: Open-Source Community GUI** *(Phase 2A)* | `johanf11/arc-node-gui` (**Public · MIT**) | Novice XBT miners & broader Bitcoin Blake2b community | Separate public repo shipping a lightweight **Tauri** desktop app (~8 MB `.dmg` for M4 Mac, `.msi` for Windows, AppImage for Linux) + optional zero-telemetry local web UI (`http://127.0.0.1:7153`). Wraps `arc-node` (`install.sh --non-interactive`, `arc-node status --json`, `arc-node switch-pool`) to provide a 3-click setup wizard, 4 traffic-light status indicators, 1-click Copy Spot Hash Order Card, and a pool dropdown (**Arc Mining Pool** default, plus Convoy / Solo / Custom) with zero accounts and zero lock-in. Includes a pluggable **Intelligence Feed** panel (free public daily Arc Hash Index headline by default; optional API/`L402` pass to unlock live server-side Pro feeds without adding DRM to the MIT app). |
| **Layer 3: Proprietary ArcXBT Commercial Platform** | Private ArcXBT repos (**Commercial / All Rights Reserved**) | ArcXBT customers & Spot-Hash buyers | Hosted Paired Status Portal (`https://pool.arcxbt.com/my-node?code=ARC-XXXX`) & multi-worker alerts, 1-click **Single-Tenant Cloud Instances** (DigitalOcean / Hetzner / Vultr at $0 6-month intro / $15/mo, accounts, billing, automated patching, mobile deploy), **Arc Hash Index** & Blake2b Spot-Hash arbitrage signals (P10–P90 order-book depth, max-bid ceilings), **Managed Stratum Ingress Relay** (`ingress.arcxbt.com`), **Coinbase Maturity Period** (`25,920`-block) payout calendar, and optional branded ArcXBT Pro client built cleanly on top of the MIT core. |

#### Shared Machine-Readable `arc-node status --json` Contract (`schema_version: 1`)
- `arc-node status --json` and `lib/status_push.sh` (`arc_build_status_payload`) share the **exact same pure-`awk` allowlist serializer** (zero `python3` or `jq` runtime dependency on macOS), guaranteeing identical zero-secret hygiene (hard denylist: never emits `.cookie`, `api.admin_password`, `bitcoin.conf`, local filesystem paths, wallet balances, private keys, or unconsented LAN IPs).
- **Exit Semantics:** Prints exactly one valid JSON object to stdout and exits `0` even when services are stopped or syncing; exits `1` (with a stderr error) only when `state.env` is missing/unreadable or `--config-dir` fails safety validation.
- **Offline / Local-Only Mode:** When `--no-telemetry` is active (or before pairing), `pair_code` is `null` and `telemetry_enabled` is `false`, allowing Layer 2 (`johanf11/arc-node-gui`) to run 100% locally offline with zero outbound network calls to ArcXBT.

```json
{
  "schema_version": 1,
  "pair_code": "ARC-7K2M",
  "telemetry_enabled": true,
  "miner_address": "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4",
  "address_type": "p2wpkh",
  "worker_name": "m4-macbook",
  "node": {
    "running": true,
    "synced": false,
    "progress_pct": 64.2,
    "tip_height": 980120,
    "mode": "local",
    "knots_version": "29.4.3.knots20260508"
  },
  "gateway": {
    "running": true,
    "pool_connected": true,
    "pool_mode": "pool",
    "pool_host": "datum.arcxbt.com",
    "pool_port": 23335,
    "ratum_version": "0.1.74"
  },
  "stratum": {
    "ready": true,
    "reachability": "tunnel",
    "public_host": "ingress.arcxbt.com",
    "public_port": 31422,
    "hash_tier": "small",
    "password_hint": "d=232830"
  },
  "services": {
    "knots": "running",
    "gateway": "running",
    "tunnel": "running"
  },
  "error_code": null,
  "updated_at": "2026-12-26T21:14:00Z"
}
```

---

## 5. Complete Technical Specification

### 5.1 Supported Platforms & Pinned Upstream Checksums (Verified)

All downloads are fetched over HTTPS into a temporary directory created with `mktemp -d`, verified via `sha256sum -c` (Linux) or `shasum -a 256 -c` (macOS) **before extraction**, and atomically installed into `~/.arcxbt/bin/`. *(Upstream Bitcoin Knots and `iohzrd/ratum` publish their official archive manifests in `SHA-256`; ArcXBT's own release bundles lead with **`BLAKE2b-256` (`BLAKE2BSUMS`)** as the primary integrity checksum, keeping `SHA-256` strictly secondary for stock macOS and upstream compatibility.)*

#### Bitcoin Knots `29.4.3.knots20260508` (Blake2b)
Source directory: `https://bitcoinknots.org/files/29.x/29.4.3.knots20260508/` *(optional GPG verification against `SHA256SUMS.asc` when `gpg` is installed)*.

| Phase | Platform / Arch | Archive Filename | Verified SHA-256 |
| :--- | :--- | :--- | :--- |
| **MVP v1.0** | macOS `arm64` (Apple Silicon M1–M4) | `bitcoin-29.4.3.knots20260508-arm64-apple-darwin.tar.gz` | `5c1a8a4df75acde2f15accc4358c678c3597b0244206ba472774e10cf9e86115` |
| **MVP v1.0** | macOS `x86_64` (Intel) | `bitcoin-29.4.3.knots20260508-x86_64-apple-darwin.tar.gz` | `43fc171bba9b54944b69790ea77bb81b4214ec1f8b54862dd927a380fbcb9d57` |
| **MVP v1.0** | Linux `x86_64` (`amd64` + WSL2) | `bitcoin-29.4.3.knots20260508-x86_64-linux-gnu.tar.gz` | `4c67f1139b668fc3b98e339dd16112c636b2c0f42c2294b98fb92d1d27943e24` |
| **MVP v1.0** | Linux `aarch64` (`arm64` / Pi 5 / Graviton) | `bitcoin-29.4.3.knots20260508-aarch64-linux-gnu.tar.gz` | `ec968672b3733751c09f3805987bd1962a4a033737d4d9334328f77298b5d7b0` |
| **Phase 2A** | Windows `x86_64` (Native) | `bitcoin-29.4.3.knots20260508-win64-pgpverifiable.zip` | `3035ee70d108f6ff7fa76b99df9e261181da34a471b30946cf5a1e5e504ec709` |

#### `iohzrd/ratum` `v0.1.74` (`ratum-gateway`, upstream AGPL-3.0)
Source directory: `https://github.com/iohzrd/ratum/releases/download/v0.1.74/`

| Phase | Platform / Arch | Archive Filename | Verified SHA-256 |
| :--- | :--- | :--- | :--- |
| **MVP v1.0** | macOS `arm64` (Apple Silicon M1–M4) | `ratum-gateway-0.1.74-aarch64-macos.tar.gz` | `147da6b714159f65bc201c635f6429e7cae51fc3c08b5f184378baa0763ac8e7` |
| **MVP v1.0** | macOS `x86_64` (Intel) | `ratum-gateway-0.1.74-x86_64-macos.tar.gz` | `078696066543998682533bad698e5a17466cbe5c4f8c4fdb14281f90a634d7dd` |
| **MVP v1.0** | Linux `x86_64` (`musl` static + WSL2) | `ratum-gateway-0.1.74-x86_64-linux-musl.tar.gz` | `e55e92502fba17923023dd9550c8fa601d1680b4fc233035465765587eb71c15` |
| **MVP v1.0** | Linux `aarch64` (`musl` static) | `ratum-gateway-0.1.74-aarch64-linux-musl.tar.gz` | `281b3b111ac6958530cad507fb3b6ef6d61621bf68225778a1d6c4d776d45d98` |
| **Phase 2A** | Windows `x86_64` (Native) | `ratum-gateway-0.1.74-x86_64-windows.zip` | `778298af64a7f3a3c293079cbbe2db06255ef86f5be484dc88d4fc635e25fb10` |

- **Shell Baseline:** `#!/usr/bin/env bash` compatible with **Bash 3.2+** (stock macOS `/bin/bash`). Requires only standard POSIX tools + `curl`, `tar`, `shasum`/`sha256sum`, `awk`, `sed` (`jq` optional; script uses safe escaping / minimal helper without failing on clean hosts).
- **Optional `--build-from-source`:** Verifies `cargo`/`rustc`, clones `iohzrd/ratum` at pinned tag `v0.1.74`, builds `cargo build --release --bin ratum-gateway`, and installs into `~/.arcxbt/bin/ratum-gateway`.
- **Optional `--runtime docker`:** Generates a Blake2b-only `docker-compose.blake2b.yml` (never `linuxserver/bitcoin-knots` or `ocean-xyz/datum_gateway`).

#### Apple Silicon M1–M4 macOS Compatibility Requirements (`arm64`)

1. **Stock `/bin/bash` 3.2.57 Strictness:** Zero `declare -A`, zero `${var,,}` / `${var^^}` (use `tr '[:upper:]' '[:lower:]'`), zero `mapfile` / `readarray`, zero `|&`, and safe empty-array expansion under `set -u` (`"${arr[@]+"${arr[@]}"}"`).
2. **Zero Xcode CLT `python3` Popup:** Fresh Macs without Xcode Command Line Tools intercept `/usr/bin/python3` with a blocking GUI install dialog. Address checksum validation (`Bech32` BIP-173, `Bech32m` BIP-350, `Base58Check`) must run in preinstalled POSIX tools (`awk`, `openssl`, `xxd`, `bc`/`shasum`), or guard `python3` strictly behind `xcode-select -p >/dev/null 2>&1` with a pure-POSIX fallback.
3. **BSD vs GNU Tool Parity:** Never use GNU `tar --wildcards`, `sed -i`, `readlink -f`, `grep -P`, `nproc`, `/proc/meminfo`, or `timeout`. Use `bsdtar`-safe temp extraction + binary discovery, `shasum -a 256` (macOS) / `sha256sum` (Linux), `sysctl -n hw.ncpu` / `hw.memsize` / `machdep.cpu.brand_string`, `df -Pk "$HOME"`, `pmset -g batt`, `mktemp -d "${TMPDIR:-/tmp}/arcxbt.XXXXXX"`, and `curl --max-time`.
4. **`arm64` Code Signing & Quarantine:** Strip `com.apple.quarantine` via `xattr -dr com.apple.quarantine` when present, smoke-test `--version` on extracted binaries, and ad-hoc sign via `codesign --force --sign -` only if unsigned/invalid so Apple Silicon M4 does not kill `ratum-gateway` with `SIGKILL (Code Signature Invalid)`.
5. **`zsh` PATH Integration:** macOS defaults to `zsh`; add or offer PATH wiring for `$HOME/.arcxbt/bin` (and `$HOME/.local/bin`) in `~/.zshrc` / `~/.zprofile` (plus `~/.bashrc` on Linux).
6. **M4 Thermal / Efficiency-Core `launchd` Scheduling:** Configure `ProcessType=Background` and `LowPriorityIO=true` on `com.arcxbt.knots.plist` so pruned Initial Block Download stays quiet on Apple Silicon Efficiency cores.

### 5.2 Filesystem Layout & Permissions

| Mode | Root Path | Service User | Key File Permissions |
| :--- | :--- | :--- | :--- |
| **`--mode local`** | `$HOME/.arcxbt/` | Current user (unprivileged) | `~/.arcxbt` `0700`, `knots/` `0700`, `bitcoin.conf` `0600`, `datum_gateway_config.json` `0600`, `.cookie` `0600` |
| **`--mode vps`** | `/var/lib/arcxbt/` & `/etc/arcxbt/` & `/usr/local/bin/` | System user `arcnode` (`/usr/sbin/nologin`) | `/etc/arcxbt` `0700`, configs `0600`, owned by `arcnode:arcnode` |

```text
~/.arcxbt/                          (0700)
├── bin/
│   ├── bitcoind                    # Knots 29.4.3.knots20260508
│   ├── bitcoin-cli                 # Knots CLI
│   ├── ratum-gateway               # iohzrd/ratum v0.1.74
│   ├── arc-tunnel                  # Optional bore / frpc client
│   └── arc-node                    # Management CLI (symlinked to ~/.local/bin/arc-node)
├── config/
│   ├── datum_gateway_config.json   (0600)
│   ├── pools.json                  # Zero-lock-in pool registry (arc, convoy, solo)
│   └── state.env                   (0600) Mode, tier, tunnel endpoint, dashboard URL
├── knots/                          (0700)
│   ├── bitcoin.conf                (0600)
│   ├── .cookie                     (0600, ephemeral per bitcoind start)
│   └── blocks/ & chainstate/
└── logs/
    ├── knots.log
    ├── ratum-gateway.log
    ├── tunnel.log
    └── submitted_blocks/
```

### 5.3 Hardware Profiles & Canonical `bitcoin.conf`

| Profile | Auto-Selection Rule | `prune` (MB) | `dbcache` (MB) | `par` | `maxmempool` (MB) | `maxconnections` | `txindex` | `blockmaxweight` | `blockreservedweight` |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **macOS Apple Silicon / Laptop** | `Darwin arm64`, or `< 16 GB` RAM / battery | `5500` | `256` | `2` | `150` | `16` | *omitted* | `785000` | `66000` |
| **macOS Intel / Linux Laptop** | `Darwin x86_64`, or Linux chassis with battery | `5500` | `256` | `2` | `150` | `16` | *omitted* | `785000` | `66000` |
| **Linux Desktop / Home Server** | Linux desktop AC, `>= 16 GB` RAM, `>= 25 GB` free | `10000` | `1024` | `4` | `300` | `24` | *omitted* | `785000` | `66000` |
| **Cloud VPS (`--mode vps`)** | Explicit `--mode vps` (`0` = full node, or `--prune-mb`) | `0` | `1024` | `0` | `300` | `40` | `1` *(only if `prune=0`)* | `785000` | `66000` |

```ini
# Generated by arc-node-installer (https://github.com/johanf11/arc-node-installer)
# Node: Bitcoin Knots 29.4.3.knots20260508 (XBT Blake2b)
# Consensus: RDTS 800,000 weight cap, 25,920-block (~180d) Coinbase Maturity Period from #979,919.

server=1
daemon=0
listen=0
prune=5500
dbcache=256
par=2
maxmempool=150
maxconnections=16

# Reserve space for pooled DATUM coinbase outputs under RDTS limit
blockmaxweight=785000
blockreservedweight=66000

# Strictly loopback-bound JSON-RPC authenticated via ephemeral .cookie
rpcbind=127.0.0.1
rpcallowip=127.0.0.1
rpcport=8332

# Instant block notification to local ratum-gateway API (resolved curl path substituted)
blocknotify=/usr/bin/curl -fsS --max-time 2 http://127.0.0.1:7152/NOTIFY >/dev/null 2>&1 || true
```

> **Hard Rule:** Never emit `txindex=1` when `prune > 0` (`bitcoind` refuses to start). In `--mode vps` with `prune=0`, `txindex=1` is enabled and `listen=1` may be set for P2P (`8333/tcp`).

### 5.4 Canonical `datum_gateway_config.json` Schema (`iohzrd/ratum` `v0.1.74`)

Matches `gateway/src/config.rs` verbatim. Invoked via `ratum-gateway -c <config_path>`.

```json
{
  "bitcoind": {
    "rpcurl": "http://127.0.0.1:8332",
    "rpccookiefile": "/Users/<user>/.arcxbt/knots/.cookie",
    "work_update_seconds": 40,
    "notify_fallback": true
  },
  "stratum": {
    "listen_addr": "127.0.0.1",
    "listen_port": 23334,
    "max_clients": 128,
    "max_clients_per_thread": 64,
    "max_threads": 2,
    "vardiff_min": 65536,
    "vardiff_target_shares_min": 3,
    "vardiff_quickdiff_count": 8,
    "vardiff_quickdiff_delta": 8,
    "share_stale_seconds": 120,
    "require_address_username": true,
    "username_modifiers": {}
  },
  "mining": {
    "pool_address": "<USER_VERIFIED_MAINNET_ADDRESS>",
    "coinbase_tag_primary": "",
    "coinbase_tag_secondary": "ArcXBT",
    "coinbase_unique_id": 4242,
    "save_submitblocks_dir": "/Users/<user>/.arcxbt/logs/submitted_blocks"
  },
  "datum": {
    "pool_host": "datum.arcxbt.com",
    "pool_port": 23335,
    "pool_pubkey": "REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY",
    "pool_url": "https://pool.arcxbt.com",
    "fallback_pools": [],
    "pool_pass_workers": true,
    "pool_pass_full_users": true,
    "pooled_mining_only": true,
    "protocol_v3": true,
    "protocol_global_timeout": 60
  },
  "api": {
    "listen_addr": "127.0.0.1",
    "listen_port": 7152,
    "miner_listen_addr": "127.0.0.1",
    "miner_listen_port": 8000,
    "admin_password": "<RANDOM_24_BYTE_HEX>",
    "modify_conf": false
  },
  "logger": {
    "log_to_console": true,
    "log_to_file": true,
    "log_file": "/Users/<user>/.arcxbt/logs/ratum-gateway.log",
    "log_rotate_daily": true,
    "log_level_console": 2,
    "log_level_file": 2
  }
}
```

**Hash-Tier `vardiff_min` Calibration Table:**

| `--hash-tier` | Hashrate Range | `vardiff_min` (Share Diff) | Equivalent SI Hash String (`diff × 2^32`) | Suggested MRR Password |
| :--- | :--- | :--- | :--- | :--- |
| `starter` | `< 10 TH/s` (home ASIC / micro) | `4096` (`512` for local GPU test) | `"17.6T"` (`"2.2T"`) | `x` |
| `small` | `10 – 100 TH/s` | `65536` | `"281.5T"` | `d=232830` (for ~100 TH/s rigs) |
| `medium` | `100 – 600 TH/s` | `262144` | `"1.13P"` | `x` (or rig-suggested `d=...`) |
| `large` | `600+ TH/s` | `8388608` | `"36.03P"` | `x` |

> **Backend Compatibility Note:** Arc's `ratum-prime` `--min-diff` MUST be `<=` the lowest supported client `vardiff_min` (`4096` or `8192`) so small home ASICs are credited rather than rejected as below-floor shares. Also note `install.sh` must refuse to launch live pooled mining if `pool_pubkey` still equals `REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY` (unless `--dry-run` or `--pool-mode solo` or explicit user `--pool-pubkey` is supplied).

### 5.5 Cryptographic Address Validation & Secret Rejection

Implemented in `lib/address.sh` (invoking minimal Python 3 standard-library math when available, with pure-Bash fallback):
- **Accepted Mainnet Formats:**
  - `bc1q...` (SegWit v0, **BIP-173 Bech32** checksum, witness program length `20` or `32` bytes).
  - `bc1p...` (Taproot v1, **BIP-350 Bech32m** checksum, witness program length `32` bytes).
  - `1...` (P2PKH, **Base58Check** double-SHA256, version byte `0x00`, 21-byte payload).
  - `3...` (P2SH, **Base58Check** double-SHA256, version byte `0x05`, 21-byte payload).
  - Explicitly rejects witness version `> 1`, pay-to-anchor, testnet (`tb1...`, `m...`, `n...`, `2...`), and `xbt1...` unless `--allow-legacy-xbt-prefix` is passed (for mock tests during `Arc_Mining_MVP` transition).
- **Secret-Leakage Prevention:**
  - Immediately rejects inputs matching WIF keys (`^[5KL][1-9A-HJ-NP-Za-km-z]{50,51}$`), extended private keys (`^(xprv|yprv|zprv|tprv)`), raw 64-hex private keys (`^[0-9a-fA-F]{64}$`), or whitespace-separated mnemonic phrases (`>= 12` words).
  - Prints a high-visibility security warning and **never echoes or logs the rejected input string**.

### 5.6 Three-Tier Spot-Hash NAT Reachability

| Tier | When Used | `stratum.listen_addr` | Behavior |
| :--- | :--- | :--- | :--- |
| **Tier 1 (Default for Spot Hash on Laptop)** | `--hash-source spot-hash --tunnel auto` | `"127.0.0.1"` | Launches pinned static outbound L4 TCP client (`~/.arcxbt/bin/arc-tunnel`, e.g., `bore` / `frpc`) forwarding `ingress.arcxbt.com:<PORT>` → `127.0.0.1:23334`. Zero router edits, 100% local block templates. |
| **Tier 2 (Home ASIC or Manual Port Forward)** | `--hash-source lan-asic` or `--tunnel custom` | `"0.0.0.0"` (LAN) | Auto-detects LAN IP (`ipconfig getifaddr en0` / `ip route get 1.1.1.1`). If manual port forward is given, probes external TCP reachability before printing Order Card. |
| **Tier 3 (Single-Tenant Cloud VPS)** | `--mode vps` | `"0.0.0.0"` | Configures UFW (`allow 22/tcp`, `allow 23334/tcp`, `deny 8332/tcp`, `deny 7152/tcp`, `deny 8000/tcp`) and prints VPS public IPv4. |

### 5.7 Service Supervision (`launchd` & `systemd`)

- **macOS (`--mode local`):** Writes LaunchAgents to `~/Library/LaunchAgents/com.arcxbt.knots.plist`, `com.arcxbt.ratum-gateway.plist`, and optionally `com.arcxbt.tunnel.plist` (`KeepAlive: true`, `RunAtLoad: true`, stdout/stderr redirected to `~/.arcxbt/logs/`). Sets `<key>ProcessType</key><string>Background</string>` and `<key>LowPriorityIO</key><true/>` on `com.arcxbt.knots.plist` for quiet Apple Silicon M4 Efficiency-core scheduling, wires `$HOME/.arcxbt/bin` into `~/.zshrc` / `~/.zprofile`, and loads via `launchctl bootstrap gui/$(id -u)`.
- **Linux Desktop (`--mode local`):** Writes user units to `~/.config/systemd/user/arc-knots.service`, `arc-ratum-gateway.service`, and optionally `arc-tunnel.service` (`Restart=always`, `RestartSec=5`, `NoNewPrivileges=true`). Activated via `systemctl --user enable --now` (with optional `loginctl enable-linger` guidance).
- **Linux VPS (`--mode vps`):** Writes system units to `/etc/systemd/system/arc-*.service` running as unprivileged `arcnode`, `LimitNOFILE=65535`, `PrivateTmp=true`, `NoNewPrivileges=true`, and configures UFW firewall rules.

### 5.8 `arc-node` CLI & `install.sh` Flag Reference

**`install.sh` Flags:**
```text
--mode <local|vps>                Deployment profile (default: local)
--address <bc1...|1...|3...>      Public XBT/Bitcoin mainnet receiving address
--worker <name>                   Worker identifier (default: sanitized hostname)
--hash-source <spot-hash|lan-asic|local-miner|vps>
--hash-tier <starter|small|medium|large>
--pool-mode <pool|solo>           Default: pool (solo sets datum.pool_host="" & pooled_mining_only=false)
--pool-host <host>                Default: datum.arcxbt.com
--pool-port <port>                Default: 23335
--pool-pubkey <128-hex>           Default: Arc Pool canonical pubkey from config/pools.json
--enable-charity-split            Enables native 0.5% ~charity modifier (Option 2 zero-fork split)
--charity-address <addr>          Override charity receiving address
--dashboard-url <url>             Default: https://pool.arcxbt.com
--tunnel <auto|none|custom>       Spot-hash NAT traversal mode
--tunnel-endpoint <host:port>     Required when --tunnel custom
--runtime <native|docker>         Default: native (verified static binaries)
--build-from-source               Build ratum-gateway locally via Cargo (pinned v0.1.74 tag)
--config-dir <path>               Default: ~/.arcxbt (local) or /etc/arcxbt (vps)
--prune-mb <mb>                   Override prune cap (0 = full node; min 550 if > 0)
--allow-legacy-xbt-prefix         Test/migration flag only (accepts xbt1... in mock harnesses)
--no-telemetry                    Disable outbound paired status heartbeat (ADR-009)
--no-browser                      Print paired Vercel URL without auto-opening browser
--no-launch                       Write configs without starting services
--dry-run                         Validate inputs & print planned actions without mutating host
--non-interactive                 Fail fast on missing flags instead of prompting
-h, --help                        Print usage
```

**`arc-node` Subcommands:**
- `status [--json]` — One-screen human-readable summary (Knots sync `%` & height, `ratum-gateway` pool status, active local miners, tunnel host:port, live Vercel status). Passing `--json` outputs the canonical `schema_version: 1` zero-secret status payload (`ADR-010`, §4.5) consumed by both the Open-Source Community GUI and the Proprietary ArcXBT Platform.
- `link [--open]` — Prints the paired Vercel 4-light GUI URL (`https://pool.arcxbt.com/my-node?code=ARC-XXXX`) and pairing code (opens browser with `--open`).
- `rental-card` — Reprints Before-You-Rent benchmarks + MiningRigRentals/TideHash/ASIC paste card (+ terminal QR when available).
- `verify [--mode live|mock] [--verbose]` — Runs 5-stage diagnostic harness (Stage 1 Knots RPC → Stage 2 DATUM handshake → Stage 3 Blake2b template & coinbase splits → Stage 4 Stratum subscribe/reachability → Stage 5 Vercel `/api/stats?miner=<ADDR>` & `height + 25920` maturity check).
- `watch` — Polls `127.0.0.1:8000/?addr=<ADDR>` and Vercel `/api/stats?miner=<ADDR>` every 10s until first valid share confirms.
- `switch-pool <arc|convoy|solo|custom>` — Atomic zero-lock-in switcher updating `datum_gateway_config.json`, validating JSON, and restarting `ratum-gateway`.
- `logs [knots|gateway|tunnel]` — Streams logs (`tail -n 50 -f`).
- `start` | `stop` | `restart` — Controls supervised services.
- `update` — Checks latest signed GitHub Release manifest and atomically swaps binaries while preserving chainstate and config.
- `uninstall [--purge-data]` — Stops & removes services and binaries (preserves `~/.arcxbt/knots/` unless `--purge-data` is explicitly confirmed).

---

## 6. Security, Supply-Chain Integrity, Licensing & Brand Guardrails

### 6.1 Threat Model & Mitigations
- **Zero-Key Guarantee:** Installer never requests, imports, reads, or transmits private keys, WIFs, `xprv`s, or seed phrases.
- **RPC & API Isolation:** `rpcbind=127.0.0.1` (`8332`), `api.listen_addr=127.0.0.1` (`7152`), `api.miner_listen_addr=127.0.0.1` (`8000`). UFW denies all three in `--mode vps`.
- **Binary Tampering & Release Integrity:** ArcXBT release builds publish **`BLAKE2BSUMS` / `BLAKE2BSUMS.asc` (`BLAKE2b-256`) as the primary release integrity checksum** alongside `checksums.json` (`blake2b_256` primary, `sha256` secondary fallback for stock macOS hosts lacking `b2sum`). Upstream Bitcoin Knots and `iohzrd/ratum` archives are verified strictly before extraction in `mktemp -d` against their pinned upstream publisher `SHA-256` digests (with optional GPG verification via `SHA256SUMS.asc`). Any mismatch exits `1` and deletes temp artifacts.
- **macOS Gatekeeper Handling:** MVP clears quarantine attribute (`xattr -dr com.apple.quarantine` — hardened in M1 to single-file `xattr -d`) explicitly with user notice for unsigned CLI binaries; Phase 2B eliminates this via Apple Developer ID notarization.
- **No Unnecessary Privilege:** `--mode local` never invokes `sudo`.
- **Credential Hygiene:** `api.admin_password` is generated with 24 random bytes of entropy; `bitcoin.conf` and `datum_gateway_config.json` are written with `umask 077` / `chmod 0600`.
- **Pool Pubkey Authenticity:** `datum.protocol_v3: true` with pinned `datum.pool_pubkey` prevents MITM redirection on TCP `23335`.

### 6.2 Licensing Separation & Open-Core Firewall (`ADR-010`)
- **Layer 1 (`johanf11/arc-node-installer`) & Layer 2 (`johanf11/arc-node-gui`):** Public **MIT License** — permissive license allowing proprietary ArcXBT commercial apps and SaaS to wrap, invoke, or embed them with zero copyleft contagion.
- **Runtime-downloaded Bitcoin Knots `29.4.3.knots20260508`:** Upstream **MIT License**.
- **Runtime-downloaded `iohzrd/ratum` `v0.1.74` (`ratum-gateway` / `ratum-prime`):** Upstream **AGPL-3.0**. Both the open-source Community GUI and the proprietary ArcXBT platform invoke unmodified `ratum-gateway` strictly as an **external OS binary** over `datum_gateway_config.json` and loopback HTTP (`127.0.0.1:7152` / `8000`) — never linking or compiling `ratum` source into proprietary binaries — ensuring zero AGPL-3.0 contagion to ArcXBT's proprietary UI, Single-Tenant Cloud Instance orchestrator, billing, or Arc Hash Index. Any future modified `ratum-prime` fork remains public under AGPL-3.0.
- **Layer 3 (Proprietary ArcXBT Commercial Platform):** Private commercial repositories (hosted pool orchestration, Single-Tenant Cloud Instance SaaS, billing, Arc Hash Index, commercial dashboard/Pro client) cleanly separated from public MIT repos.

### 6.3 Canonical Brand & Terminology Guardrails (`DESIGN.md` v2.0.0)
All CLI text, docs, and companion web UI MUST follow `DESIGN.md` v2.0.0:
- **Approved Terms:** `XBT` / `Bitcoin`, `Dedicated Cloud Node` / `Single-Tenant Cloud Instance`, `Block Template Sovereignty`, `Coinbase Maturity Period`, `Transaction Processing Fee`, `Sovereign Hashrate`.
- **Avoid:** Legacy marketing hype terms, hidden fee language, calling single-tenant VPS hosting a shared rental contract, describing the `25,920`-block consensus rule as an operator-controlled freeze, or promising guaranteed returns.
- **Visual System (for Vercel / `arcxbt.ai.studio`):** Crisp Fintech Daylight (`#F8F7F4` canvas, `#F1EFEA` surface, `#FFFFFF` cards, `#E2DFD7` borders), Studio Carbon (`#0C0D0F` / `#1B1E23` / `#2A2F37`), Baton Orange (`#FF5700` / `#E04D00`), `Plus Jakarta Sans` + `IBM Plex Mono` (`tabular-nums`).

---

## 7. Cross-Repo Integration Contract

| Surface | Owns | Integration Contract with `johanf11/arc-node-installer` |
| :--- | :--- | :--- |
| **`johanf11/arc-node-installer`** *(Layer 1 · Public MIT Core Engine — This Spec)* | `install.sh`, `arc-node`, `lib/*.sh`, `config/pools.json`, `AI-SETUP-PROMPT.md`, CI & signed GitHub Releases, Phase 2 native CLI/server packages | Publishes single-file `install.sh`, `arc-node` (including canonical `status --json` `schema_version: 1`), **`BLAKE2BSUMS`**, **`BLAKE2BSUMS.asc`**, secondary `SHA256SUMS` (stock macOS fallback), and `checksums.json` (`blake2b_256` primary, `sha256` secondary) on every `v*` GitHub Release. |
| **`johanf11/arc-node-gui`** *(Phase 2A · Public MIT Community GUI)* | Lightweight Tauri desktop app (`.dmg` / `.msi` / AppImage) + optional zero-telemetry local web UI (`127.0.0.1:7153`) | Wraps `arc-node status --json`, `install.sh --non-interactive`, and `arc-node switch-pool` with zero accounts, zero lock-in, and zero cloud dependency (`ADR-010`). |
| **`johanf11/Arc_Mining_MVP`** (`https://pool.arcxbt.com`) *(Layer 3 · Proprietary ArcXBT Commercial Platform)* | AWS EC2 `ratum-prime` pool backend, `db_logger.py` `/stats.json` adapter, `api/stats.js`, **`/api/node-status` (24h TTL) & `/my-node?code=ARC-XXXX` 4-light GUI**, Vercel dashboard UI, Terraform IaC *(plus future Cloud Node SaaS & Arc Hash Index repos)* | Links "Download Shell Installer" & "Inspect GitHub Source" to `johanf11/arc-node-installer` latest release; reads `checksums.json` to display **`BLAKE2b-256`** prominently in the verification footer (with secondary `SHA-256` toggle for stock macOS); hosts `/my-node` Paired 4-Light Status GUI (`ADR-009`) consuming `/api/node-status` (`schema_version: 1`) + `/api/stats`; migrates address validation from `xbt1...` to `bc1q`/`bc1p`/`1`/`3`; wires `POOL_API_URL` for live Stage 5 verification; deprecates `client-onboarding/connect-to-pool.sh`. |
| **`https://arcxbt.ai.studio`** *(Layer 3 · Proprietary ArcXBT Commercial Platform)* | Marketing site, P&L estimator, interactive 4-step wizard | Replaces incompatible SHA-256 Docker zip with canonical `johanf11/arc-node-installer` 1-liner + download + **`BLAKE2b-256`** primary checksum pill (with secondary `SHA-256` macOS toggle); switches Stratum URI to `stratum+tcp://`; adds Spot Hash (MiningRigRentals/TideHash) to Step 2; adds Step 4 link to `https://pool.arcxbt.com/my-node` & `/?miner=<ADDR>`. |

---

## 8. Phase 2 Cross-Platform Native Optimization & Zero-Terminal Desktop Roadmap

| Phase | Target | Packaging & OS-Specific Optimizations |
| :--- | :--- | :--- |
| **Phase 1 (MVP v1.0)** | macOS (`arm64`/`x86_64`), Linux (`x86_64`/`aarch64`), Windows via **WSL2** | Single-file open-source `install.sh` + `arc-node` CLI (including `status --json` `schema_version: 1`); verified static binaries; outbound L4 TCP tunnel; **Paired Vercel 4-Light Status GUI (`/my-node?code=ARC-XXXX`, `ADR-009`)**. |
| **Phase 2A (Open-Source Community GUI)** | **`johanf11/arc-node-gui` (Public MIT Tauri App + local `127.0.0.1:7153` UI)** | Lightweight **Tauri** desktop wrapper (~8 MB `.dmg` for M4 Mac, `.msi` for Windows, AppImage for Linux) consuming `arc-node status --json` with the 4-light visual setup wizard, menu-bar / system-tray green light, zero accounts, and zero lock-in (`ADR-010`). |
| **Phase 2B** | **Windows 10/11 CLI / Service** | PowerShell bootstrapper (`install.ps1`) + signed `.msi` service using pinned `win64` Knots & `ratum-gateway` zips; native Windows Service wrapper; Windows Defender Firewall rules (loopback `8332`, optional `23334`). |
| **Phase 2C** | **macOS Native Packaging** | Apple Developer ID signed & notarized `.dmg` + Homebrew tap (`brew install johanf11/tap/arc-node`); zero Gatekeeper prompt; Apple Silicon thermal scheduling (`taskpolicy -b`) and battery-power auto-throttle. |
| **Phase 2D** | **Linux & Home Servers** | Signed `.deb` / `.rpm` / AppImage packages with `systemd` sandboxing (`ProtectHome`, `MemoryMax`, `CPUQuota`), plus pre-configured **Start9 (`StartOS .s9pk`)** and **Umbrel** server apps. |
| **Phase 2E (Proprietary ArcXBT Commercial)** | **ArcXBT Commercial Cloud & Branded Pro Client (Private)** | Closed-source 1-click **Single-Tenant Cloud Instances** ($0 6-mo intro / $15/mo on DigitalOcean / Hetzner / Vultr), managed Stratum relay, and hosted fleet alerts built cleanly on top of the MIT core (`ADR-010`). **Monetization Note — Arc Hash Index Pro:** optional proprietary server-side API (pluggable into the Layer 2 MIT GUI without DRM) serving live P10–P90 Blake2b order-book depth, Regime A arbitrage alerts, and per-rig delivered efficiency audits; unlocked via sats/month **Lightning `L402`**, **Prepaid XBT Pass** (avoiding dust/fee erosion on monthly L1 transfers), or automatically free via **Mine-to-Unlock** for active Arc Mining Pool miners. |
