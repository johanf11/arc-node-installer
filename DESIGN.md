---
title: ArcXBT Ecosystem — Unified Design System (DESIGN.md)
version: 3.0.0
status: canonical
audience: AI Coding Agents, Frontend Engineers, Desktop / Menu Bar App Engineers
scope: ArcXBT Web (arcxbt.com), Arc Hash Index, Pool Dashboard, Desktop & Menu Bar Apps
---

# ArcXBT Ecosystem — Unified Design System (`DESIGN.md` v3.0.0)

> **Agent Directive:** Treat this document as the single source of truth across **all** ArcXBT repositories (marketing web, `Arc Hash Index`, `pool-server`, `arc-node-installer`, and desktop / menu bar apps). When in doubt, prioritize **Square / Stripe / Cash App / Apple restraint**: flat paper-like surfaces, crisp typography, tabular numerals, `1px` hairlines, and zero nested box clutter.

---

## 1. Design Philosophy: Square · Stripe · Cash App · Apple

1. **Paper-Like Surfaces, Not Card Soup:** Avoid wrapping every list item, step, or metric in bordered cards (`rounded-xl border p-4`). Use the canvas itself (`#F8F7F4` or `#0C0D0F`) separated by `1px` hairlines (`divide-y` / `border-y`).
2. **Neutral Data First:** Never colorize market prices, yields, or rates red/green to force a judgment. Keep numbers in primary ink (`#0C0D0F` / `#F5F4F0`) and reserve semantic colors (`#168A56`, `#C27803`, `#C93B2B`) strictly for explicit operational states (`LIVE`, `Safe-to-Rent` gates, `Handshake → Job Dispatched → Shares Flowing`, or error alerts).
3. **60-30-10 Restraint:**
   - **60% Canvas:** Cloud Light `#F8F7F4` (default web/docs/desktop) or Studio Carbon `#0C0D0F` (telemetry).
   - **30% Structure:** Surface `#F1EFEA` / `#1B1E23` and `1px` hairline borders `#E2DFD7` / `#2A2F37`.
   - **10% Accent:** Baton Orange `#FF5700` (hover `#E04D00`) for primary CTAs, active nav indicators, and the Arc mark node dot.
4. **Zero Hype, Zero Crypto Clichés:** No neon glows, no 3D coins, no pickaxes, no muddy gradients, no heavy drop shadows.

---

## 2. Design Tokens (Cross-Platform)

### Color Palette
| Token | Role | Cloud Light (Default) | Studio Carbon (Telemetry) |
| :--- | :--- | :--- | :--- |
| `bg-canvas` | Primary app / window background | `#F8F7F4` | `#0C0D0F` |
| `bg-surface` | Secondary rows, hover states, tracks | `#F1EFEA` | `#1B1E23` |
| `bg-elevated` | Active modals, popovers, inputs | `#FFFFFF` | `#14171C` |
| `border-subtle` | `1px` hairline dividers & strokes | `#E2DFD7` | `#2A2F37` |
| `text-primary` | Headings, primary metrics, body | `#0C0D0F` | `#F5F4F0` |
| `text-secondary` | Labels, units, metadata, captions | `#6B7280` (or `#6E6B63` footnotes) | `#9BA1AA` |
| `accent-primary` | Baton Orange CTAs & active markers | `#FF5700` | `#FF5700` |
| `accent-hover` | Primary CTA hover/pressed | `#E04D00` | `#E04D00` |
| `status-healthy` | Synced node, verified gate, live badge | `#168A56` | `#168A56` |
| `status-maturing` | Immature coinbase (`< 25,920` blocks) | `#C27803` | `#C27803` |
| `status-critical` | Disconnected / unreachable / error | `#C93B2B` | `#C93B2B` |

### Typography & Spatial Grid
- **UI & Display Font:** `Plus Jakarta Sans` (`400`, `500`, `600`, `700`) — on native macOS/desktop apps where web fonts aren't bundled, pair with `-apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif`. Tight negative tracking on headings (`-0.02em` to `-0.03em`).
- **Monospace Telemetry Font:** `IBM Plex Mono` (`400`, `500`, `600`) — always set `font-variant-numeric: tabular-nums` on every number, hash, port, block height, and `sats/TH/d` readout.
- **8px Spacing Grid:** `4px` (micro), `8px`, `12px`, `16px`, `24px`, `32px`, `48px`.
- **Corner Radii:** Popovers / Windows / Cards = `12px` · Buttons / Inputs / Terminal Blocks = `8px`–`12px` · Pills / Status Dots = `9999px`.
- **Elevation:** `0 1px 3px rgba(0, 0, 0, 0.04)` max on light surfaces; never heavy blurred shadows.

---

## 3. Desktop & Menu Bar App Guidelines (macOS / Electron / Tauri / SwiftUI)

When building a **menu bar or desktop companion app** (e.g. node/gateway monitor, hash index ticker, or launcher):

1. **Menu Bar Popover Geometry:**
   - Width: `360px–420px` fixed popover width; max height `560px–640px` with clean vertical scroll only if needed.
   - Outer padding: `16px` (`2 × 8px`). Section dividers: `1px solid #E2DFD7` (light) or `#2A2F37` (carbon).
   - **No nested cards inside the popover:** Stack sections vertically using hairline `divide-y` rows (like Apple Control Center / Cash App / Stripe Dashboard), not bordered boxes inside boxes.
2. **Menu Bar Icon & Status Indicator:**
   - Use the **180-degree Arc mark** as a monochrome template icon in the macOS menu bar, optionally paired with a compact `tabular-nums` readout (e.g., `LIVE` or synced block height).
   - Inside the popover header, show: `ArcXBT` wordmark + single status pill (`LIVE` in `#168A56` or `SYNCING` in `#C27803` or `OFFLINE` in `#C93B2B`).
3. **Dense Telemetry Row Pattern (Two-Line Symmetry):**
   - Keep metric strips flat and aligned:
     - Top line: `11px–12px` muted label (`Plus Jakarta Sans`)
     - Primary value: `16px–18px` bold `IBM Plex Mono` `tabular-nums` (neutral ink, never red/green)
     - Sub-label: `11px` muted `IBM Plex Mono` (USD conversion or context)
4. **Action Controls & Terminal Integration:**
   - Keep primary actions as clean pill or `8px`-radius buttons (`#FF5700` for the single primary CTA, hairline secondary buttons for `Copy Endpoint`, `Open /my-node`, `View Logs`).
   - Any copyable command or endpoint (`~/.arcxbt/bin/arc-node status`, `0.tcp.ngrok.io:XXXXX`) must use a single-click Copy button that swaps to `Copied` (`#168A56`) for `2000ms`.
5. **Security & Read-Only Separation:**
   - Desktop apps executing local CLI commands (`~/.arcxbt/bin/arc-node start all`, `switch-pool`, `verify --mode live`) must clearly distinguish **local control** from the **read-only `/my-node` web dashboard**. Never expose or log `.cookie` credentials, RPC passwords, or private keys.

---

## 4. Web & Documentation Patterns (`arcxbt.com` & `Arc Hash Index`)

- **Flat Benchmark Strip (4-Column):** `border-y` + `sm:divide-x` on `#F8F7F4`, neutral figures (`P50 Ask Clearing Rate`, `All-In Cost (85% Eff.)`, `Theoretical Network Yield`, `Target Efficiency`), with a quiet `11px` `#6E6B63` unit footnote below (`*Prices & yields denominated in BTC satoshis (sats/TH/d) and USD; mined block rewards settle in Bitcoin XBT (Blake2b).`).
- **Paper-Like `/docs` Standard (Square Developer Docs style):**
  - Clean `h2`/`h3`/`h4` headings, `15px` prose (`leading-[1.7]`), simple numbered/bulleted lists, flat `border-b` tables, and `#18181B` dark copyable terminal blocks (`rounded-xl`) with 1-click Copy buttons.
  - Reserve callouts for critical warnings only using a single flat `border-l-[3px] border-[#FF5700]` bar.

---

## 5. Protocol & Terminology Guardrails (Strict)

| Rule | MUST Use | MUST NOT Use |
| :--- | :--- | :--- |
| **Algorithm** | **Blake2b** | `Blake2b-256`, `SHA-256`, or any mention of `256` |
| **Chain / Asset** | **Bitcoin XBT**, **Bitcoin Knots (`29.4.3+`)** | `Crypto`, `Digital Gold`, `Coins`, `B-Chain` |
| **Gateway / Pool** | **DATUM**, **`ratum-gateway` (`0.1.74`)**, **TIDES** | Legacy custodial pool language |
| **Marketplaces** | **MiningRigRentals (MRR)**, **TideHash** | `NiceHash` |
| **Fees** | Launch month: DATUM **0%**, Stratum **1.00%**. After launch month: DATUM **1.00%**, Stratum **1.50%**. Solo **0%**. Live numbers live in `config/pools.json`. | Hidden fees or guaranteed returns |
| **Maturity** | **25,920-block (~180-day) Coinbase Maturity Period** | `Payout Lockup`, `Holding Period` |
| **Custody** | **Zero Key Custody** (direct `bc1q...` / `bc1p...` coinbase outputs) | Custodial balances, `APY`, `Passive Income` |

---

## 6. Agent Pre-Flight Checklist

- [ ] Canvas is `#F8F7F4` (Cloud Light) or `#0C0D0F` (Studio Carbon) with `1px` hairlines (`#E2DFD7` / `#2A2F37`).
- [ ] No nested card boxes around prose, lists, steps, or compact menu-bar rows.
- [ ] Numbers use `IBM Plex Mono` + `tabular-nums` in neutral ink (no green/red judgment colors on prices/yields).
- [ ] Copyable commands/endpoints have 1-click Copy feedback (`2000ms`).
- [ ] Zero occurrences of `256`, `NiceHash`, `Cloud Mining`, `Crypto`, `APY`, or `Passive Income`.
