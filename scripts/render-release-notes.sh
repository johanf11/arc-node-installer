#!/usr/bin/env bash
# scripts/render-release-notes.sh — Render GitHub Release notes pointing at the
# official public repository (buildquietly11/arc-node-installer).
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/render-release-notes.sh --tag <vX.Y.Z> --dir <dist-dir> [--signed <true|false>] [--out <file>] [--repo <owner/repo>]

Options:
  --tag <vX.Y.Z>          Release tag (required)
  --dir <dist-dir>        Directory containing BLAKE2BSUMS, SHA256SUMS, checksums.json (required)
  --signed <true|false>   Whether BLAKE2BSUMS.asc is attached (default: false)
  --out <file>            Write markdown to file instead of stdout
  --repo <owner/repo>     Public GitHub repository for download links (default: buildquietly11/arc-node-installer)
  -h, --help              Show this help message
EOF_USAGE
}

_die() {
  printf '[render-release-notes][ERROR] %s\n' "$1" >&2
  exit 1
}

TAG_NAME=""
DIST_DIR=""
SIGNED="false"
OUT_FILE=""
PUBLIC_REPO="buildquietly11/arc-node-installer"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --tag)
      [ "$#" -ge 2 ] || _die "Missing value for --tag"
      TAG_NAME="$2"
      shift 2
      ;;
    --dir)
      [ "$#" -ge 2 ] || _die "Missing value for --dir"
      DIST_DIR="$2"
      shift 2
      ;;
    --signed)
      [ "$#" -ge 2 ] || _die "Missing value for --signed"
      SIGNED="$2"
      shift 2
      ;;
    --out)
      [ "$#" -ge 2 ] || _die "Missing value for --out"
      OUT_FILE="$2"
      shift 2
      ;;
    --repo)
      [ "$#" -ge 2 ] || _die "Missing value for --repo"
      PUBLIC_REPO="$2"
      shift 2
      ;;
    -h|--help)
      _usage
      exit 0
      ;;
    *)
      _die "Unknown option: $1"
      ;;
  esac
done

[ -n "$TAG_NAME" ] || _die "Missing --tag"
[ -n "$DIST_DIR" ] || _die "Missing --dir"
command -v jq >/dev/null 2>&1 || _die "jq is required"

[ -f "${DIST_DIR}/BLAKE2BSUMS" ] || _die "Missing ${DIST_DIR}/BLAKE2BSUMS"
[ -f "${DIST_DIR}/SHA256SUMS" ] || _die "Missing ${DIST_DIR}/SHA256SUMS"
[ -f "${DIST_DIR}/checksums.json" ] || _die "Missing ${DIST_DIR}/checksums.json"

INST_B2="$(awk '$2 == "install.sh" {print $1}' "${DIST_DIR}/BLAKE2BSUMS")"
CLI_B2="$(awk '$2 == "arc-node" {print $1}' "${DIST_DIR}/BLAKE2BSUMS")"
DMG_B2="$(awk '$2 == "ArcNodeInstaller.dmg" {print $1}' "${DIST_DIR}/BLAKE2BSUMS")"
INST_SHA="$(awk '$2 == "install.sh" {print $1}' "${DIST_DIR}/SHA256SUMS")"
CLI_SHA="$(awk '$2 == "arc-node" {print $1}' "${DIST_DIR}/SHA256SUMS")"
DMG_SHA="$(awk '$2 == "ArcNodeInstaller.dmg" {print $1}' "${DIST_DIR}/SHA256SUMS")"
INST_FP="$(jq -r '.assets["install.sh"].fingerprint // empty' "${DIST_DIR}/checksums.json")"
DMG_FP="$(jq -r '.assets["ArcNodeInstaller.dmg"].fingerprint // empty' "${DIST_DIR}/checksums.json")"

[ -n "$INST_B2" ] || _die "Missing BLAKE2b-256 for install.sh"
[ -n "$CLI_B2" ] || _die "Missing BLAKE2b-256 for arc-node"
[ -n "$DMG_B2" ] || _die "Missing BLAKE2b-256 for ArcNodeInstaller.dmg"
[ -n "$INST_SHA" ] || _die "Missing SHA-256 for install.sh"
[ -n "$CLI_SHA" ] || _die "Missing SHA-256 for arc-node"
[ -n "$DMG_SHA" ] || _die "Missing SHA-256 for ArcNodeInstaller.dmg"
[ -n "$INST_FP" ] || _die "Missing fingerprint for install.sh"
[ -n "$DMG_FP" ] || _die "Missing fingerprint for ArcNodeInstaller.dmg"

SIG_NOTE='Unsigned (configure `GPG_PRIVATE_KEY` repository secret to emit `BLAKE2BSUMS.asc`).'
if [ "$SIGNED" = "true" ]; then
  SIG_NOTE='Detached GPG signature attached as `BLAKE2BSUMS.asc`.'
fi

BASE_URL="https://github.com/${PUBLIC_REPO}/releases"

_render() {
  cat <<EOF_NOTES
## Arc Node Installer \`${TAG_NAME}\` (XBT Blake2b)

Sovereign, pruned **Bitcoin Knots \`29.4.3.knots20260508\`** (Blake2b) + **\`ratum-gateway v0.1.74\`** installer for **Arc Mining Pool**.

### Quick Install (macOS / Linux / WSL2)
\`\`\`bash
curl -fsSL ${BASE_URL}/download/${TAG_NAME}/install.sh | bash
\`\`\`

### macOS disk image
Direct download: [\`ArcNodeInstaller.dmg\`](${BASE_URL}/download/${TAG_NAME}/ArcNodeInstaller.dmg)

Latest stable URL: \`${BASE_URL}/latest/download/ArcNodeInstaller.dmg\`

This DMG is **unsigned and not notarized**. If macOS shows **"Arc Node Installer" Not Opened**, click **Done**, open **System Settings → Privacy & Security**, click **Open Anyway**, then confirm **Open**. You can also run \`xattr -dr com.apple.quarantine ArcNodeInstaller.dmg\`.

### Hash Security Fingerprint
Compare these short fingerprints with the installer output, [\`FINGERPRINT\`](${BASE_URL}/download/${TAG_NAME}/FINGERPRINT), and arcxbt.com:

| Asset | Fingerprint | SHA-256 |
| :--- | :--- | :--- |
| \`install.sh\` | \`${INST_FP}\` | \`${INST_SHA}\` |
| \`ArcNodeInstaller.dmg\` | \`${DMG_FP}\` | \`${DMG_SHA}\` |
| \`arc-node\` | — | \`${CLI_SHA}\` |

Checksums for every artifact are in [\`SHA256SUMS\`](${BASE_URL}/download/${TAG_NAME}/SHA256SUMS).

### Integrity Checksums (Primary: \`BLAKE2b-256\`)
| Asset | \`BLAKE2b-256\` (Primary) |
| :--- | :--- |
| \`install.sh\` | \`${INST_B2}\` |
| \`arc-node\` | \`${CLI_B2}\` |
| \`ArcNodeInstaller.dmg\` | \`${DMG_B2}\` |

- **Verify (SHA-256, stock macOS):**
  \`\`\`bash
  curl -fsSLO ${BASE_URL}/download/${TAG_NAME}/install.sh
  curl -fsSLO ${BASE_URL}/download/${TAG_NAME}/SHA256SUMS
  shasum -a 256 -c SHA256SUMS --ignore-missing
  \`\`\`
- **Verify (primary \`BLAKE2b-256\`):**
  \`\`\`bash
  curl -fsSLO ${BASE_URL}/download/${TAG_NAME}/BLAKE2BSUMS
  b2sum -l 256 -c BLAKE2BSUMS --ignore-missing
  \`\`\`
- **GPG Signature:** ${SIG_NOTE}

The installer verifies pinned SHA-256 hashes of Bitcoin Knots and \`ratum-gateway\` **before** extracting those archives, and aborts on mismatch.
EOF_NOTES
}

if [ -n "$OUT_FILE" ]; then
  _render > "$OUT_FILE"
else
  _render
fi
