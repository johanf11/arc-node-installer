---
name: arc-node-installer-release
description: Official Arc Node Installer release workflow. Use when cutting the next installer tag, rebuilding release hashes, mirroring to buildquietly11, and verifying the DMG download plus arcxbt.com docs.
---

# Arc Node Installer Release

Use this skill whenever Arc Node Installer needs a new public release.

## Repositories

- Development source: `johanf11/arc-node-installer`
- Official public mirror: `buildquietly11/arc-node-installer`
- Website docs: `https://www.arcxbt.com/docs/node-installer`
- Homepage download button: `https://www.arcxbt.com/`

The website uses stable `releases/latest/download/...` URLs. Do not hardcode a hash or fingerprint in the docs.

## Release steps

1. Start from a clean `main` checkout of `johanf11/arc-node-installer`.
2. Read the last stable tag (`v1.0.5` after `v1.0.4`, and so on). The next tag is the next patch: `bash scripts/next-release-tag.sh`.
3. Preview with `bash scripts/release-next.sh --dry-run`.
4. Cut the release with `bash scripts/release-next.sh`.
   - Rebuilds local `SHA256SUMS`, `BLAKE2BSUMS`, `FINGERPRINT`, and `checksums.json` for `install.sh` / `arc-node`.
   - Pushes an annotated `vX.Y.Z` tag.
   - The existing **Release** workflow rebuilds those hashes, builds `ArcNodeInstaller.dmg` on macOS, records the DMG in every manifest, and publishes the GitHub Release.
   - The **Mirror** workflow pushes the same tag to `buildquietly11/arc-node-installer`, which runs its own Release workflow.
5. Wait until both releases contain `ArcNodeInstaller.dmg`, `SHA256SUMS`, `BLAKE2BSUMS`, `FINGERPRINT`, `checksums.json`, `install.sh`, and `arc-node`.
6. Verify with `bash scripts/verify-release.sh --tag vX.Y.Z`.
   - Official and development DMG URLs must download.
   - `SHA256SUMS` must match the DMG.
   - `FINGERPRINT` must list `ArcNodeInstaller.dmg`.
   - `https://www.arcxbt.com/` must still point **Download Installer** at the official latest DMG URL.
   - `https://www.arcxbt.com/docs/node-installer` must still document download, fingerprint, `SHA256SUMS`, `FINGERPRINT`, and the official open-source repo.

## GitHub UI

Actions → **Cut Release** → Run workflow. Leave the tag blank to increment the last stable release. That workflow tags `main`, then dispatches **Release** and **Mirror** because a `GITHUB_TOKEN` tag push does not start those workflows. Confirm **Release**, **Mirror**, and the official **Release** run all succeed, then run `bash scripts/verify-release.sh`.

## Do not

- Reuse or move an existing tag.
- Publish a release that lacks the DMG or fingerprint files.
- Point the website at `johanf11` download URLs. Public downloads use `buildquietly11`.
- Hardcode a release hash in ArcXBT docs. Docs must keep linking to `releases/latest/download/FINGERPRINT` and `SHA256SUMS`.
- Treat a `main` mirror as a release. A new tag is required before `releases/latest` changes.

## Done when

- The new tag exists on both repos.
- `https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg` returns the DMG.
- `verify-release.sh` passes, including the docs check.
