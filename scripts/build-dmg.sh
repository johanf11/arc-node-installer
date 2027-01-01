#!/usr/bin/env bash
# scripts/build-dmg.sh — Build the unsigned macOS disk image ArcNodeInstaller.dmg
# containing the standalone installer, a double-clickable launcher, and verify notes.
# Requires macOS hdiutil. Compatible with stock macOS /bin/bash 3.2.57+.

set -euo pipefail

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/build-dmg.sh --install <dist/install.sh> --out <ArcNodeInstaller.dmg> [--sums-dir <dist>]

Options:
  --install <path>     Bundled standalone install.sh to place in the DMG
  --out <path>         Output DMG path (filename should be ArcNodeInstaller.dmg)
  --sums-dir <dir>     Optional directory with SHA256SUMS / FINGERPRINT / README notes
  -h, --help           Show this help message
EOF_USAGE
}

_die() {
  printf '[build-dmg][ERROR] %s\n' "$1" >&2
  exit 1
}

INSTALL_SH=""
OUT_DMG=""
SUMS_DIR=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --install)
      [ "$#" -ge 2 ] || _die "Missing value for --install"
      INSTALL_SH="$2"
      shift 2
      ;;
    --out)
      [ "$#" -ge 2 ] || _die "Missing value for --out"
      OUT_DMG="$2"
      shift 2
      ;;
    --sums-dir)
      [ "$#" -ge 2 ] || _die "Missing value for --sums-dir"
      SUMS_DIR="$2"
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

[ -n "$INSTALL_SH" ] || _die "Missing --install"
[ -n "$OUT_DMG" ] || _die "Missing --out"
[ -f "$INSTALL_SH" ] || _die "Installer not found: ${INSTALL_SH}"

if [ "$(uname -s 2>/dev/null || printf '')" != "Darwin" ]; then
  _die "DMG creation requires macOS hdiutil."
fi
if ! command -v hdiutil >/dev/null 2>&1; then
  _die "hdiutil is required to create ArcNodeInstaller.dmg."
fi

OUT_DIR="$(dirname "$OUT_DMG")"
mkdir -p "$OUT_DIR" || _die "Failed to create ${OUT_DIR}"

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-dmg.XXXXXX")" || _die "mktemp failed"
trap 'rm -rf "$STAGE"' EXIT INT TERM

VOL_DIR="${STAGE}/Arc Node Installer"
mkdir -p "$VOL_DIR" || _die "Failed to create DMG staging directory"

cp "$INSTALL_SH" "${VOL_DIR}/install.sh" || _die "Failed to copy install.sh"
chmod 0755 "${VOL_DIR}/install.sh"

cat > "${VOL_DIR}/Install Arc Node.command" <<'EOF_COMMAND'
#!/bin/bash
# Double-click launcher for the Arc Node Installer.
cd "$(dirname "$0")" || exit 1
if [ ! -f "./install.sh" ]; then
  echo "install.sh is missing from this disk image." >&2
  exit 1
fi
echo "Starting Arc Node Installer..."
echo "Compare the Hash Security Fingerprint printed below with arcxbt.com or the GitHub Release."
echo
exec /bin/bash ./install.sh
EOF_COMMAND
chmod 0755 "${VOL_DIR}/Install Arc Node.command"

if [ -n "$SUMS_DIR" ]; then
  if [ -f "${SUMS_DIR}/SHA256SUMS" ]; then
    cp "${SUMS_DIR}/SHA256SUMS" "${VOL_DIR}/SHA256SUMS"
  fi
  if [ -f "${SUMS_DIR}/FINGERPRINT" ]; then
    cp "${SUMS_DIR}/FINGERPRINT" "${VOL_DIR}/FINGERPRINT"
  fi
  if [ -f "${SUMS_DIR}/BLAKE2BSUMS" ]; then
    cp "${SUMS_DIR}/BLAKE2BSUMS" "${VOL_DIR}/BLAKE2BSUMS"
  fi
fi

INSTALL_SHA=""
INSTALL_FP=""
if command -v shasum >/dev/null 2>&1; then
  INSTALL_SHA="$(shasum -a 256 "${VOL_DIR}/install.sh" | awk '{print $1}')"
elif command -v sha256sum >/dev/null 2>&1; then
  INSTALL_SHA="$(sha256sum "${VOL_DIR}/install.sh" | awk '{print $1}')"
fi
if [ -n "$INSTALL_SHA" ]; then
  INSTALL_FP="$(printf '%s %s %s %s' "${INSTALL_SHA:0:4}" "${INSTALL_SHA:4:4}" "${INSTALL_SHA:8:4}" "${INSTALL_SHA:12:4}")"
fi

{
  printf 'Arc Node Installer for macOS\n'
  printf '============================\n\n'
  printf 'This disk image contains the open-source XBT (Blake2b) Bitcoin Knots +\n'
  printf 'DATUM gateway installer. It is currently unsigned and not notarized.\n\n'
  printf 'Hash Security Fingerprint (install.sh): %s\n' "${INSTALL_FP:-see FINGERPRINT}"
  printf 'SHA-256 (install.sh): %s\n\n' "${INSTALL_SHA:-see SHA256SUMS}"
  printf 'Verify before running:\n'
  printf '  1. Compare the fingerprint above with arcxbt.com or the GitHub Release.\n'
  printf '  2. In Terminal: shasum -a 256 install.sh\n'
  printf '  3. Confirm the digest matches SHA256SUMS from the same release.\n\n'
  printf 'Gatekeeper (unsigned download):\n'
  printf '  - Right-click ArcNodeInstaller.dmg and choose Open, then confirm.\n'
  printf '  - If macOS still blocks it: System Settings -> Privacy & Security -> Open Anyway.\n'
  printf '  - Or clear quarantine: xattr -dr com.apple.quarantine ArcNodeInstaller.dmg\n'
  printf '  - Then open "Install Arc Node.command" (right-click -> Open the first time).\n\n'
  printf 'The installer verifies pinned SHA-256 hashes of Bitcoin Knots and\n'
  printf 'ratum-gateway before extracting or installing those binaries.\n'
} > "${VOL_DIR}/README.txt"

rm -f "$OUT_DMG"
hdiutil create \
  -volname "Arc Node Installer" \
  -srcfolder "$VOL_DIR" \
  -ov \
  -format UDZO \
  "$OUT_DMG" >/dev/null || _die "hdiutil create failed"

[ -f "$OUT_DMG" ] || _die "DMG was not created: ${OUT_DMG}"
printf '[build-dmg][OK] Wrote %s\n' "$OUT_DMG"
