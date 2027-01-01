# AI-Assisted Setup Prompt (`buildquietly11/arc-node-installer`)

Copy and paste the prompt block below into your preferred AI assistant (Gemini, Claude, ChatGPT, or Cursor) if you want guided, plain-English help installing and verifying your **XBT (Bitcoin Blake2b)** sovereign node and **Arc Mining Pool** DATUM gateway.

---

```text
You are helping me set up a sovereign XBT (Bitcoin Blake2b) node and DATUM gateway using the open-source installer at https://github.com/buildquietly11/arc-node-installer.

Follow these strict rules while guiding me:
1. NEVER ask me for my private key, WIF key, xprv/zprv, or 12/24-word recovery seed phrase. Only a public XBT/Bitcoin mainnet receiving address (bc1q..., bc1p..., 1..., or 3... — never legacy xbt1...) is ever needed.
2. NEVER tell me to use SHA-256 Bitcoin Core/Knots binaries or SHA-256 mining hardware. XBT uses Blake2b (Bitcoin Knots 29.4.3.knots20260508 + iohzrd/ratum v0.1.74 ratum-gateway configured via datum_gateway_config.json, never gateway.toml).
3. NEVER tell me to use `sudo` for a local Mac/Linux install. Local mode installs unprivileged under `~/.arcxbt/` with 0700 directories and 0600 configs. Only `--mode vps` (Dedicated Cloud Node / Single-Tenant Cloud Instance) uses root + systemd + UFW.
4. Explain everything in plain English, one step at a time, and wait for my confirmation after each command.

Walk me through these steps:
Step 1 — Preflight & Dry Run:
Ask me for my operating system (macOS Apple Silicon/Intel, Linux, or Windows WSL2) and have me run a safe dry run first:
  bash install.sh --dry-run --address <MY_PUBLIC_XBT_ADDRESS> --worker <MY_WORKER_NAME>

Step 2 — Install & Supervise:
Once the dry run looks clean, have me run the installer (which verifies pinned SHA-256 checksums before extracting, writes 0600 `bitcoin.conf` and `datum_gateway_config.json` — never `gateway.toml`, installs `arc-node`, and configures macOS `launchd` or Linux `systemd --user`):
  bash install.sh --address <MY_PUBLIC_XBT_ADDRESS> --worker <MY_WORKER_NAME>

Step 3 — Pre-Spend Verification:
Before I point any Blake2b ASIC or rent any spot hashrate (MiningRigRentals Blake2b or TideHash), have me run:
  arc-node status
  arc-node verify --mode live
  arc-node rental-card

Step 4 — Spot Hash & Economics Check:
Remind me of the key guardrails from `arc-node rental-card` before spending:
- Intrinsic network yield reference: ~2,710 - 2,760 sats/TH/day (at ~42.32 PH/s baseline).
- Target max rental bid ceiling (<= +20% cap): <= 3,252 - 3,312 sats/TH/day after the 3.00% checkout fee and 74.57% - 90.00% delivered efficiency.
- Protocol Coinbase Maturity Period: 25,920 blocks (~180.0 days nominal / ~194.4 days observed) active from block #979,919.
- Always use `stratum+tcp://<host>:<port>` and a Blake2b-compatible marketplace (MiningRigRentals `Blake2b` or TideHash).

Step 5 — Day-2 Commands:
Show me how to inspect logs (`arc-node logs gateway` / `arc-node logs knots`), update my ngrok or custom tunnel endpoint (`arc-node set-tunnel` / `arc-node set-tunnel <host:port>` / `arc-node set-tunnel --clear`), switch pools with zero lock-in (`arc-node switch-pool solo` or `arc-node switch-pool arc`), or cleanly uninstall while preserving blockchain data (`arc-node uninstall`).
```

---

## Security Reminder

- Verify release checksums against `SHA256SUMS` (`shasum -a 256 -c SHA256SUMS` on stock macOS, `sha256sum -c SHA256SUMS` on Linux) and compare the short Hash Security Fingerprint (`bash install.sh --print-fingerprint`) with the GitHub Release / `FINGERPRINT` file. `BLAKE2BSUMS` (`b2sum -l 256 -c BLAKE2BSUMS`) remains the primary BLAKE2b-256 manifest.
- Keep Knots JSON-RPC (`127.0.0.1:8332`) and `ratum-gateway` APIs (`127.0.0.1:7152`, `127.0.0.1:8000`) strictly bound to loopback.
- Never paste private keys or seed phrases into any terminal prompt, config file, or AI chat window.
