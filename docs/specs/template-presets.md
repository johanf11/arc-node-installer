# Template presets

Positioning: **DATUM-first with an easy on-ramp.**

With DATUM, the miner's own Knots node builds the block. With hosted Stratum, Arc builds the block. Hosted Stratum is never labeled DATUM.

## Tiers

### Default: one-click DATUM

The installer runs the user's own Bitcoin Knots node and `ratum-gateway`. The gateway speaks DATUM to `datum.arcxbt.com:23335`. The default preset is `arc-standard`.

The Mac app starts `install.sh --template-preset arc-standard`, so a first launch does not add a preset prompt. A terminal install can still show the picker. Press Enter to keep Arc Standard.

### Advanced: custom policy

`--template-preset custom --template-config <path>` loads a preset JSON file. The file must use schema version 1, set `blockmaxweight=785000` and `blockreservedweight=66000`, and use only the allowlisted Knots keys below.

`arc-node preset set custom --template-config <path>` switches an existing install to that file.

### On-ramp: hosted Stratum

Hosted Stratum is not in this installer. Installer presets stay DATUM-only: the miner's own Knots node builds the block.

The on-ramp starts with exactly two presets, each on its own port on `stratum.arcxbt.com`. Both are labeled **Arc-built template**. Neither is DATUM.

| Preset | Endpoint | Label |
| --- | --- | --- |
| `arc-standard` | `stratum.arcxbt.com:23334` | Arc-built template |
| `knots-filtered` | `stratum.arcxbt.com:23337` | Arc-built template |

Hosted `arc-standard` uses `stratum+tcp://stratum.arcxbt.com:23334`. These ports match `johanf11/Arc_Mining_MVP` PR #1. Local gateway Stratum on a miner laptop is also `23334`; that is a different machine, so sharing the number is fine. The DATUM pool stays `datum.arcxbt.com:23335`. Port `23336` is loopback-only on the pool host and stays closed. `knots-filtered` on `23337` is reserved until the pool host can serve a second template policy. `core-default`, `max-fees`, and custom presets are not offered on the hosted on-ramp at launch.

`johanf11/Arc_Mining_MVP` builds this later. The upgrade path is: install this node, choose the same preset id locally, and point hash at the local gateway's Stratum port instead of the hosted endpoint. After that upgrade, the miner's own node builds the block.

## Who builds the block

1. A block template is the list of transactions a miner hashes.
2. In DATUM mode, the miner's Knots node builds that template, and `ratum-gateway` sends it to the pool.
3. In hosted Stratum, an Arc server builds the template and the miner only hashes it. That job is an Arc-built template.
4. Hash rentals such as MiningRigRentals Blake2B and TideHash speak Stratum to a public host and port. They do not speak DATUM.
5. NiceHash has no Blake2b market, so it cannot mine XBT. Laptop mining is for learning, not meaningful earnings.

## Preset file format

Each file is `config/template-presets/<id>.json`:

```json
{
  "schema_version": 1,
  "id": "arc-standard",
  "name": "Arc Standard",
  "description": "One sentence for a first-time miner.",
  "bitcoin_conf": {
    "blockmaxweight": "785000",
    "blockreservedweight": "66000"
  }
}
```

`ratum-gateway` v0.1.74 `gateway/src/config.rs` has no block-template policy keys. Presets change Knots `bitcoin.conf` only. The gateway keeps building jobs from the local node over RPC.

## Built-in presets

Installer presets are DATUM-only. The miner's own node builds the block. Hosted Stratum reuses only `arc-standard` and `knots-filtered`, and those hosted jobs are Arc-built templates.

Every preset keeps `blockmaxweight=785000` and `blockreservedweight=66000`. Those values stay explicit because Knots 29.4.3 `-corepolicy=1` would otherwise soft-set `blockmaxweight=4000000`, and the RDTS weight cap is 800000.

| id | Description | Key settings |
| --- | --- | --- |
| `arc-standard` | Default. Knots defaults plus Arc weight limits. | `corepolicy=0`, `blockmaxweight=785000`, `blockreservedweight=66000` |
| `core-default` | Bitcoin Core relay defaults on Knots. | `corepolicy=1`, same weight limits |
| `knots-filtered` | Knots spam filters on, with a 42-byte data-carrier limit. | `datacarriersize=42`, `rejectparasites=1`, `rejecttokens=1`, `datacarrierfullcount=1`, `rejectdeadbranches=1`, `rejectbpub=1` |
| `max-fees` | Most permissive standard policy, so leftover space can take more paying transactions. | `corepolicy=1`, `acceptnonstdtxn=0`, `minrelaytxfee=0.00000100`, `blockmintxfee=0.00000001` |

Knots 29.4.3 caps `datacarriersize` at 83 (`MAX_OUTPUT_DATA_SIZE`). Current Bitcoin Core's larger OP_RETURN default cannot be reproduced on this Knots build. `core-default` therefore means `-corepolicy=1`, not a byte-for-byte copy of today's Core.

`max-fees` does not set `acceptnonstdtxn=1`. Non-standard transactions are outside standard policy.

## Switching later

```bash
arc-node preset list
arc-node preset show knots-filtered
arc-node preset set max-fees
```

`preset set` rewrites `bitcoin.conf`, updates `state.env`, and restarts Knots and the gateway unless `--no-restart` is passed. Hardware tuning already in `bitcoin.conf` is preserved.

## Validation

- Unknown preset ids fail.
- `custom` requires a readable JSON file.
- Unsupported `bitcoin.conf` keys fail.
- `blockmaxweight` must be `785000` and `blockreservedweight` must be `66000`.
- `datacarriersize` must be an integer from 0 to 83.

## Open questions

- Fees: launch month is 30 days from `launch_date`. Launch month: DATUM `0` bps, hosted Stratum `100` bps. After: DATUM `100` bps, hosted Stratum `150` bps. Leave `launch_date` unset until the owner picks it.
- Whether `knots-filtered` should stay at 42 bytes or use the Knots default of 83.

## What Arc_Mining_MVP needs

- Serve hosted Stratum on `stratum.arcxbt.com` with exactly two launch presets: `arc-standard` and `knots-filtered`.
- Give each preset its own port. `arc-standard` is `23334`. `knots-filtered` is reserved on `23337`. Keep `23336` closed; it is loopback-only on the pool host.
- Run one pool-side Knots node and `ratum-gateway` pair per hosted preset, using that preset's `bitcoin.conf`.
- Label both endpoints **Arc-built template**. Do not label them DATUM.
- Keep `datum.arcxbt.com:23335` as the DATUM pool port, separate from hosted Stratum.
- Open the chosen Stratum ports in the pool firewall. Today the pool host exposes DATUM `23335` and SSH only.
- Document the upgrade path from a hosted port to a local DATUM node that keeps the same preset id.
- Do not add `core-default`, `max-fees`, or custom hosted presets until the owner asks.

## Verified against

- Bitcoin Knots `v29.4.3.knots20260508`: `src/init.cpp` (`-corepolicy` interactions, including `blockmaxweight` soft-set to 4000000), `src/policy/policy.h`, `src/consensus/consensus.h` (`MAX_OUTPUT_DATA_SIZE=83`, `REDUCED_DATA_MAX_BLOCK_WEIGHT=800000`), and `share/examples/bitcoin.conf`.
- `iohzrd/ratum` `v0.1.74` `gateway/src/config.rs`: gateway config has `bitcoind`, `stratum`, `mining`, `datum`, `api`, and `logger`. No preset policy keys.
