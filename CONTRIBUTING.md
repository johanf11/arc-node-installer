# Contributing to `arc-node-installer`

Thank you for contributing to the open-source **Arc Node Installer** (`MIT` License).

## Architecture & Scope

- **Layer 1 (This Repo — MIT):** Terminal installer (`install.sh`), `arc-node` CLI (`bin/arc-node`), modular shell libraries (`lib/*.sh`), pool & gateway config templates (`config/*`), test suite (`tests/*`), and deterministic release bundler (`scripts/bundle.sh`).
- **AGPL-3.0 Boundary:** `ratum-gateway` is invoked strictly as an external, unmodified upstream binary via `datum_gateway_config.json` and loopback HTTP (`127.0.0.1:7152` / `8000`).

## Shell Compatibility & Security Rules

1. **Bash 3.2+ Portable:** Target stock macOS `/bin/bash` (3.2.57). Avoid `declare -A`, `${var,,}` / `${var^^}` (use `tr`), `mapfile`, `|&`, `sed -i`, `readlink -f`, and `grep -P`. Use `"${arr[@]+"${arr[@]}"}"` under `set -u`.
2. **Zero-Key Guarantee:** Never accept, store, echo, or log private keys, WIF strings, `xprv`/`zprv`, or seed phrases.
3. **Zero Xcode CLT Popup on macOS:** Never invoke `/usr/bin/python3` unguarded on macOS.
4. **Canonical Naming:** Always write **Blake2b** in user-facing UI and docs.

## Local Verification

Run the full lint, config, unit/integration, and deterministic bundle checks before opening a PR:

```bash
shellcheck -S warning -e SC2034 install.sh bin/arc-node lib/*.sh scripts/*.sh tests/*.sh
bats tests/
jq . config/pools.json config/datum_gateway_config.example.json
bash tests/verify_config.sh
bash scripts/bundle.sh --version 1.0.0 && (cd dist && b2sum -l 256 -c BLAKE2BSUMS && sha256sum -c SHA256SUMS)
bats tests/release.bats
```

## Releases

Follow [`docs/RELEASE.md`](docs/RELEASE.md). Preview with `bash scripts/release-next.sh --dry-run`, publish with `bash scripts/release-next.sh`, then confirm `bash scripts/verify-release.sh`.
