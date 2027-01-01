---
name: arcxbt-design
description: Apply the ArcXBT design system to installer docs, CLI summaries, and any user-facing copy. Use when changing README, docs, install summaries, or terminology.
---

# ArcXBT design workflow

Read [`DESIGN.md`](../../../DESIGN.md) before changing user-facing installer text. Do not wait for the owner to restate the terminology or fee rules.

## Rules

- Use Blake2b, Bitcoin XBT, DATUM, and the fee schedule in `config/pools.json`.
- Do not use NiceHash, Blake2b-256, Crypto, APY, Passive Income, or Cloud Mining.
- Keep summaries short. State the launch-month fee and the later fee once.
- DATUM is the preferred path. Hosted Stratum is the on-ramp, fallback, and failover, labeled Arc-built template.

## Before finishing

Run the verification commands in `AGENTS.md`.
