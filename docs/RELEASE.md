# Arc Node Installer Release Workflow

Use this procedure for every public installer release.

## What a release does

1. Reads the last stable tag and chooses the next patch tag (`v1.0.5` → `v1.0.6`).
2. Rebuilds release hashes: `SHA256SUMS`, `BLAKE2BSUMS`, `FINGERPRINT`, and `checksums.json`.
3. Pushes the new tag on `johanf11/arc-node-installer`.
4. Lets **Release** build `install.sh`, `arc-node`, and `ArcNodeInstaller.dmg`, then record the DMG in every hash manifest.
5. Lets **Mirror** push the tag to `buildquietly11/arc-node-installer`.
6. Verifies both downloads and confirms `https://www.arcxbt.com/` plus `/docs/node-installer` still point at the official latest DMG, checksums, and fingerprint.

## Commands

```bash
bash scripts/next-release-tag.sh
bash scripts/release-next.sh --dry-run
bash scripts/release-next.sh
bash scripts/verify-release.sh --tag v1.0.5
```

GitHub UI: **Actions → Cut Release → Run workflow**. Leave the tag blank to increment the last stable release. Cut Release tags `main`, then dispatches **Release** and **Mirror**.

## Public URLs

- DMG: `https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg`
- Checksums: `https://github.com/buildquietly11/arc-node-installer/releases/latest/download/SHA256SUMS`
- Fingerprint: `https://github.com/buildquietly11/arc-node-installer/releases/latest/download/FINGERPRINT`

Do not hardcode a hash in the website docs. After each release, confirm those latest URLs work and that the docs still link to them.
