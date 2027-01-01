# Arc Node Installer (`arc-node-installer`)

**Open-source, novice-friendly terminal installer for a sovereign XBT (Blake2b) Bitcoin Knots `29.4.3+` node and local DATUM gateway (`ratum-gateway`) with zero pool lock-in.**

> *Your node is the new bank. Your block is the new ledger.* — Mine. Earn. Decentralize.

---

## Quick Start (`v1.0.0`)

```bash
# Direct verifiable GitHub Release (no Docker, Rust, or sudo required in local mode)
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/latest/download/install.sh | bash
```

Or pin `v1.0.0` explicitly:

```bash
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/download/v1.0.0/install.sh | bash
```

### macOS disk image

Direct download (stable filename on every tagged release):

```text
https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg
```

Checksums for that DMG and every other release artifact are published in:

```text
https://github.com/buildquietly11/arc-node-installer/releases/latest/download/SHA256SUMS
```

The DMG is currently **unsigned and not notarized**. ArcXBT is not an Apple Developer ID signer, so macOS may show **“Arc Node Installer” Not Opened**. If that happens:

1. Click **Done**.
2. Open **System Settings → Privacy & Security**.
3. Scroll down to the message about **Arc Node Installer** and click **Open Anyway**.
4. Confirm **Open**.

Then double-click **Arc Node Installer**. Terminal opens and runs the install script, which downloads Bitcoin Knots and `ratum-gateway`.

You can also clear the download quarantine:

```bash
xattr -dr com.apple.quarantine ArcNodeInstaller.dmg
```

### Hash Security Fingerprint

Each release publishes a short fingerprint: the first 16 hex digits of the artifact SHA-256, grouped as `XXXX XXXX XXXX XXXX`. Compare the value printed by the installer with the GitHub Release notes, [`FINGERPRINT`](https://github.com/buildquietly11/arc-node-installer/releases/latest/download/FINGERPRINT), [`checksums.json`](https://github.com/buildquietly11/arc-node-installer/releases/latest/download/checksums.json), or arcxbt.com.

```bash
# Print the fingerprint of a downloaded installer
bash install.sh --print-fingerprint

# Or compute it yourself (stock macOS / Linux)
shasum -a 256 install.sh          # macOS
sha256sum install.sh              # Linux
```

The installer also verifies the pinned SHA-256 of Bitcoin Knots and `ratum-gateway` **before** extracting those archives, and aborts if a digest does not match.

### Verify Before Executing

```bash
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/latest/download/install.sh -o install.sh
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/latest/download/SHA256SUMS -o SHA256SUMS
shasum -a 256 -c SHA256SUMS --ignore-missing   # stock macOS
# sha256sum -c SHA256SUMS --ignore-missing     # Linux

# Primary BLAKE2b-256 manifest (requires b2sum / coreutils):
curl -fsSL https://github.com/buildquietly11/arc-node-installer/releases/latest/download/BLAKE2BSUMS -o BLAKE2BSUMS
b2sum -l 256 -c BLAKE2BSUMS --ignore-missing
```

---

## DATUM and Stratum

Arc is DATUM-first with an easy on-ramp. Your Knots node builds the block template, and `ratum-gateway` sends that template to the pool over DATUM. A hosted Stratum service, when it exists, builds the template on Arc's servers; that path is an Arc-built template, not DATUM. The launch on-ramp offers only `arc-standard` and `knots-filtered`, on `stratum.arcxbt.com:23334` and reserved `stratum.arcxbt.com:23337`. Installer presets stay DATUM-only: your own node builds the block. After install, add `stratum+tcp://stratum.arcxbt.com:23334` as the miner backup pool with the same username. Failover only — skips DATUM, Arc builds the block, billed at the Stratum rate. MiningRigRentals Blake2B and TideHash rentals speak Stratum to a public host and port. NiceHash has no Blake2b market, so it cannot mine XBT. Laptop mining is for learning, not meaningful earnings.

The default template preset is `arc-standard`. Switch later with `arc-node preset set <id>`. Details: [`docs/specs/template-presets.md`](docs/specs/template-presets.md).

## Everyday `arc-node` CLI Commands

```bash
arc-node status              # One-screen node, gateway, pool, and sync summary
arc-node status --json       # Zero-secret ADR-010 JSON status (for GUIs/scripts)
arc-node link --open         # Open your paired read-only /my-node status page
arc-node verify --mode live  # 5-stage node, RPC, template, and Stratum check
arc-node rental-card         # Print Before-You-Rent benchmarks & Stratum order card
arc-node set-tunnel          # Auto-detect active ngrok TCP endpoint (or pass host:port / --clear)
arc-node logs gateway        # Stream ratum-gateway logs (or: knots, tunnel)

# Zero lock-in: switch pools or go 100% solo locally anytime
arc-node preset list
arc-node preset set knots-filtered
arc-node switch-pool solo
arc-node switch-pool arc
arc-node switch-pool custom --pool-host <host> --pool-port <port> --pool-pubkey <128-hex>
```

> **Shrike Wallet Users:** Your pruned node stores its chainstate in `~/.arcxbt/knots` (local mode) with loopback JSON-RPC on `127.0.0.1:8332`. Uninstalling (`arc-node uninstall`) preserves `~/.arcxbt/knots` by default unless `--purge-data` is explicitly confirmed.

---

## Restarting Your Node & ngrok

When you restart `ngrok tcp 23334` (or change your VPS/port-forward endpoint), ngrok assigns a new public forwarding port. Update `state.env` and push a fresh `/my-node` heartbeat without manually editing config files:

```bash
# Auto-detect active ngrok TCP tunnel from http://127.0.0.1:4040/api/tunnels
arc-node set-tunnel

# Or pass an explicit endpoint (tcp:// and stratum+tcp:// schemes are stripped cleanly)
arc-node set-tunnel 0.tcp.ngrok.io:27721

# Clear custom tunnel endpoint (resets ARC_TUNNEL_MODE="none")
arc-node set-tunnel --clear
```

> **Note:** Always use ngrok's assigned public forwarding port (e.g., `27721`), not your local Stratum port (`23334`).

---

## Key Guarantees

- **Zero Key Custody**: Accepts only public Bitcoin (Blake2b) mainnet receiving addresses (`bc1q...`, `bc1p...`, `1...`, `3...`) with full checksum verification. Never asks for, stores, or logs private keys or seed phrases.
- **Native Blake2b Stack**: Pins verified **Bitcoin Knots `29.4.3.knots20260508`** and **`iohzrd/ratum` `v0.1.74` (`ratum-gateway`)** binaries. Release integrity leads with **`BLAKE2BSUMS`**, and **`SHA256SUMS`** lists a SHA-256 for every release artifact (including `ArcNodeInstaller.dmg`). The installer prints a short **Hash Security Fingerprint** you can compare with the Release page or arcxbt.com.
- **Loopback Isolation**: Binds JSON-RPC (`127.0.0.1:8332`) and gateway APIs (`127.0.0.1:7152`, `127.0.0.1:8000`) strictly to loopback with ephemeral `.cookie` authentication.
- **Zero Lock-In**: Defaults to **Arc Mining Pool** (`datum.arcxbt.com:23335`) while keeping third-party DATUM pools and 0%-fee Solo mode one local command away (`arc-node switch-pool`).
- **Paired Read-Only Dashboard**: Monitor sync, templates, and Stratum readiness on [`https://pool.arcxbt.com/my-node`](https://pool.arcxbt.com/my-node) (`--no-telemetry` disables all outbound status pushes).
- **Technical Docs**: Full guides at [`https://www.arcxbt.com/docs`](https://www.arcxbt.com/docs).

---

## Documentation

| Document | Purpose |
| :--- | :--- |
| [`docs/DESIGN_AND_ARCHITECTURE.md`](docs/DESIGN_AND_ARCHITECTURE.md) | Complete Architecture Spec (ADRs, Mermaid diagrams, novice UX, pinned binaries, `bitcoin.conf` & `datum_gateway_config.json` schemas, security model). |
| [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) | Milestone roadmap, `lib/*.sh` API contracts, and acceptance gates. |
| [`docs/SPOT_HASH_GUIDE.md`](docs/SPOT_HASH_GUIDE.md) | Guide for MiningRigRentals (`Blake2B`), TideHash, and local Blake2b ASICs. |
| [`AI-SETUP-PROMPT.md`](AI-SETUP-PROMPT.md) | Copy-pasteable prompt for AI-guided setup. |
| [`SECURITY.md`](SECURITY.md) | Zero-key guarantees, loopback isolation, checksum verification, and disclosure policy. |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Development workflow, Bash 3.2 portability rules, and test/lint commands. |
| [`AGENTS.md`](AGENTS.md) | Coding-agent contract, canonical installer release workflow, and the one-line pool pubkey swap. |
| [`docs/RELEASE.md`](docs/RELEASE.md) | Pointer to the release workflow in `AGENTS.md`. |
| [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) | Upstream licensing notices for Bitcoin Knots (MIT) and `iohzrd/ratum` (AGPL-3.0). |

## License

This repository's installer scripts, configs, tests, and documentation are released under the [MIT License](LICENSE). Runtime-downloaded binaries retain their upstream licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
