# Sovereign Hashrate & Spot-Hash Guide (XBT Blake2b)

This guide explains how to connect **Blake2b** hashrate to your local **`ratum-gateway`** and **Bitcoin Knots `29.4.3+`** node while keeping **Block Template Sovereignty** 100% on your own machine.

> **Algorithm Requirement:** XBT (Bitcoin Blake2b / BTCB2) uses **Blake2b** (164-byte v2 block headers). Only Blake2b-compatible spot-hash marketplaces, Sia-family Blake2b ASICs, and Blake2b GPU miners can submit valid shares. Standard SHA-256 mining equipment and SHA-256-only hash marketplaces are incompatible.

---

## 1. Pre-Spend Flight Check (Do This First)

Never rent external hashrate until your local node and gateway pass verification:

```bash
arc-node status
arc-node verify --mode live
arc-node rental-card
```

Confirm all three before spending:
1. **Bitcoin Knots RPC** (`127.0.0.1:8332`) is online with `blockmaxweight=785000` and `blockreservedweight=66000`.
2. **`ratum-gateway`** (`127.0.0.1:7152`) is connected to Arc Mining Pool (`datum.arcxbt.com:23335`, introductory `0%` DATUM fee, limited time) or running in sovereign solo mode.
3. **Stratum endpoint** (`stratum+tcp://<host>:<port>`) is reachable from the internet (for spot hash) or your LAN (for local ASICs).

---

## 2. Before-You-Rent Economics Guardrails

Reference benchmarks printed by `arc-node rental-card`:

| Metric | Reference Baseline | Operator Guidance |
| :--- | :--- | :--- |
| **Network Hashrate / Block Reward** | `~42.32 PH/s` · `3.125 – 3.133 XBT` | Baseline global difficulty, block subsidy, and Transaction Processing Fees. |
| **Intrinsic Network Yield** | `2,710 – 2,760 sats/TH/day` | Theoretical gross yield at 100% uptime and 0% fee (`10.0 min` nominal block spacing). |
| **Max Recommended Rental Bid (`<= +20%`)** | **`<= 3,252 – 3,312 sats/TH/day`** | Avoid overpaying when marketplace asks exceed this ceiling after the `3.00%` checkout fee and `74.57% – 90.00%` delivered efficiency. |
| **Pool vs. Solo Variance (`100 TH/s`)** | `E[T] ≈ 70.5 hrs` (`~2.9 – 3.2 days`) | Solo mining carries high Poisson variance; Arc Mining Pool (introductory `0%` DATUM fee, limited time) smooths payouts while preserving local Block Template Sovereignty. |
| **Coinbase Maturity Period** | **`25,920 blocks`** (`~180.0d` nominal / `~194.4d` obs.) | Consensus rule active from block `#979,919` under Bitcoin Knots `29.4.3+`. Newly mined rewards appear at your address immediately and become spendable after `25,920` confirmations. |

---

## 3. Supported Spot-Hash Marketplaces (`Blake2B`)

All three marketplaces below support **Blake2b** over standard `stratum+tcp://`:

### 3.1 MiningRigRentals (`Blake2B`)
1. Open the **Blake2B** marketplace on MiningRigRentals.
2. Check the rig's **RPI (Rig Performance Index)** and effective price in `sats/TH/day` against the `<= 3,252 – 3,312 sats/TH/day` ceiling.
3. Under **Pool Configuration**, paste the exact values from `arc-node rental-card`:
   - **Pool Host:** `<your-public-host-or-vps-ip>` *(Stratum host from `arc-node rental-card`. Do not paste `datum.arcxbt.com` or port `23335`; that endpoint is DATUM, not Stratum.)*
   - **Port:** `<assigned-port-or-23334>`
   - **Workername:** `<YOUR_XBT_ADDRESS>.<WORKER>` *(append `~charity` if you enabled the optional `0.5%` charity split)*
   - **Password:** `x` *(or `d=232830` for ~100 TH/s rigs on the `small` tier)*

### 3.2 TideHash (`Blake2B`)
1. Select the **Blake2B** algorithm market.
2. Enter `stratum+tcp://<host>:<port>`, your `<YOUR_XBT_ADDRESS>.<WORKER>` workername, and password `x` (or rig-suggested `d=...`).
3. Start with a short test order (1–3 hours) to confirm delivered efficiency and zero stale-share spikes.

---

## 4. Hash-Tier Difficulty Calibration (`vardiff_min`)

Match `--hash-tier` during install to the size of your rental or ASIC so shares arrive smoothly without flooding or starving your gateway:

| Tier | Hashrate Range | `vardiff_min` | Suggested Password |
| :--- | :--- | :--- | :--- |
| `starter` | `< 10 TH/s` (home ASIC / local GPU) | `4096` (`512` local GPU) | `x` |
| `small` | `10 – 100 TH/s` | `65536` | `d=232830` (for ~100 TH/s MRR rigs) or `x` |
| `medium` | `100 – 600 TH/s` | `262144` | `x` (or rig-suggested `d=...`) |
| `large` | `600+ TH/s` | `8388608` | `x` |

---

## 5. Local Blake2b Hardware (LAN ASICs & GPU Test Miners)

If you own physical Blake2b hardware on your home network, you do not need an external tunnel—re-run or configure with `--hash-source lan-asic` (binds `0.0.0.0:23334` on your LAN):

- **Supported Blake2b ASICs:** Goldshell SC series (`SC-Box`, `SC5`, `SC6`), Antminer A3, iBeLink BM-S3.
- **Local GPU / Test Miner:** `Blake2bCudaMiner` pointed at `stratum+tcp://127.0.0.1:23334`.
- **Stratum URL:** `stratum+tcp://<YOUR_LAN_IP>:23334`
- **Workername:** `<YOUR_XBT_ADDRESS>.<WORKER>`

---

## 6. Three-Tier Reachability Summary

| Setup | Recommended Mode | Stratum Bind | Notes |
| :--- | :--- | :--- | :--- |
| **Laptop + Spot Hash** | `--mode local --hash-source spot-hash --tunnel auto` | `127.0.0.1:23334` | Uses outbound L4 TCP bridge (Milestone M3) with zero router edits; block templates stay 100% local. |
| **Laptop + Router Port Forward / Custom Tunnel** | `--mode local --hash-source spot-hash --tunnel custom --tunnel-endpoint <host:port>` | `0.0.0.0:23334` | Forward only TCP `23334`. Never forward `8332`, `7152`, or `8000`. |
| **Dedicated Cloud Node (VPS)** | `--mode vps --hash-source vps` | `0.0.0.0:23334` | Configures UFW (`allow 22/tcp`, `allow 23334/tcp`, `deny 8332/tcp`, `deny 7152/tcp`, `deny 8000/tcp`). |

---

## 7. Zero Lock-In Pool Switching & Live Verification

- **Check live dashboard:** `https://pool-server.vercel.app/?miner=<YOUR_XBT_ADDRESS>`
- **Stream live gateway logs:** `arc-node logs gateway`
- **Switch to sovereign solo mining anytime:**
  ```bash
  arc-node switch-pool solo
  ```
- **Switch back to Arc Mining Pool:**
  ```bash
  arc-node switch-pool arc --pool-pubkey <128_HEX_PUBKEY>
  ```
