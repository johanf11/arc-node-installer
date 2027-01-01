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

Hosted Stratum is not in this installer. The planned endpoint is `stratum.arcxbt.com`, served later by pool-side `ratum-gateway` instances in `johanf11/Arc_Mining_MVP`, one instance per preset.

Label that path **Arc-built template**. Do not call it DATUM. The upgrade path is: install this node, keep the same preset id, and point hash at the local gateway's Stratum port instead of the hosted endpoint.

## Who builds the block

1. A block template is the list of transactions a miner hashes.
2. In DATUM mode, the miner's Knots node builds that template, and `ratum-gateway` sends it to the pool.
3. In hosted Stratum, an Arc server builds the template and the miner only hashes it.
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

- DATUM fee discount: owner decision. Default is no discount. Pool fee stays the configured pool fee for DATUM and, later, for hosted Stratum unless the owner changes that.
- Hosted Stratum host, ports, and whether each preset gets its own port: Arc_Mining_MVP work.
- Whether `knots-filtered` should stay at 42 bytes or use the Knots default of 83.

## Verified against

- Bitcoin Knots `v29.4.3.knots20260508`: `src/init.cpp` (`-corepolicy` interactions, including `blockmaxweight` soft-set to 4000000), `src/policy/policy.h`, `src/consensus/consensus.h` (`MAX_OUTPUT_DATA_SIZE=83`, `REDUCED_DATA_MAX_BLOCK_WEIGHT=800000`), and `share/examples/bitcoin.conf`.
- `iohzrd/ratum` `v0.1.74` `gateway/src/config.rs`: gateway config has `bitcoind`, `stratum`, `mining`, `datum`, `api`, and `logger`. No preset policy keys.
