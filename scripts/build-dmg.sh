#!/usr/bin/env bash
# scripts/build-dmg.sh — Build the unsigned macOS disk image ArcNodeInstaller.dmg
# containing the standalone installer, a double-clickable Mac app that starts the
# install script in Terminal, and verify notes.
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
case "$OUT_DMG" in
  *.dmg) ;;
  *) _die "Output path must end in .dmg: ${OUT_DMG}" ;;
esac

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
APP_DIR="${VOL_DIR}/Arc Node Installer.app"
VERIFY_DIR="${VOL_DIR}/Verify"
mkdir -p "$VOL_DIR" "$VERIFY_DIR" \
  "${APP_DIR}/Contents/MacOS" \
  "${APP_DIR}/Contents/Resources" \
  || _die "Failed to create DMG staging directory"

cp "$INSTALL_SH" "${VOL_DIR}/install.sh" || _die "Failed to copy install.sh"
chmod 0755 "${VOL_DIR}/install.sh"

# Shared Terminal launcher. The Mac app opens this file so the install wizard
# has a TTY and can download Bitcoin Knots and ratum-gateway.
cat > "${VOL_DIR}/Install Arc Node.command" <<'EOF_COMMAND'
#!/bin/bash
# Double-click launcher for the Arc Node Installer.
set -u

_pause() {
  printf '\nPress Return to close this window.\n'
  IFS= read -r _ || true
}

cd "$(dirname "$0")" || {
  echo "Could not open the Arc Node Installer disk image." >&2
  _pause
  exit 1
}

if command -v xattr >/dev/null 2>&1; then
  xattr -dr com.apple.quarantine . >/dev/null 2>&1 || true
fi

if [ ! -f "./install.sh" ]; then
  echo "install.sh is missing from this disk image." >&2
  _pause
  exit 1
fi

chmod 0755 ./install.sh >/dev/null 2>&1 || true

echo "Starting Arc Node Installer..."
echo "This script downloads and verifies Bitcoin Knots and ratum-gateway."
echo "Compare the Hash Security Fingerprint printed below with arcxbt.com or the GitHub Release."
echo

/bin/bash ./install.sh
status=$?
echo
if [ "$status" -eq 0 ]; then
  echo "Installer finished."
else
  echo "Installer stopped with status ${status}."
fi
_pause
exit "$status"
EOF_COMMAND
chmod 0755 "${VOL_DIR}/Install Arc Node.command"

cat > "${APP_DIR}/Contents/Info.plist" <<'EOF_PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>ArcNodeInstaller</string>
  <key>CFBundleIdentifier</key>
  <string>com.arcxbt.node-installer</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Arc Node Installer</string>
  <key>CFBundleDisplayName</key>
  <string>Arc Node Installer</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1.0</string>
  <key>LSMinimumSystemVersion</key>
  <string>11.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF_PLIST

printf 'APPL????' > "${APP_DIR}/Contents/PkgInfo"

cat > "${APP_DIR}/Contents/MacOS/ArcNodeInstaller" <<'EOF_APP'
#!/bin/bash
# Launch the DMG install script in Terminal. A raw .app has no TTY, and the
# installer wizard needs one before it can download Knots and ratum-gateway.
set -u

_alert() {
  /usr/bin/osascript -e "display alert \"Arc Node Installer\" message \"$1\" as critical" >/dev/null 2>&1 || true
}

HERE="$(CDPATH='' cd -- "$(dirname "$0")" && pwd -P)" || {
  _alert "Could not locate the installer app."
  exit 1
}
VOL_DIR="$(CDPATH='' cd -- "${HERE}/../../.." && pwd -P)" || {
  _alert "Could not locate the disk image."
  exit 1
}
COMMAND="${VOL_DIR}/Install Arc Node.command"

if [ ! -f "${VOL_DIR}/install.sh" ] || [ ! -f "$COMMAND" ]; then
  _alert "install.sh is missing from this disk image."
  exit 1
fi

if command -v xattr >/dev/null 2>&1; then
  xattr -dr com.apple.quarantine "$VOL_DIR" >/dev/null 2>&1 || true
fi
chmod 0755 "$COMMAND" "${VOL_DIR}/install.sh" >/dev/null 2>&1 || true

if ! /usr/bin/open -a Terminal "$COMMAND"; then
  _alert "Could not open Terminal to start the installer."
  exit 1
fi
EOF_APP
chmod 0755 "${APP_DIR}/Contents/MacOS/ArcNodeInstaller"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$APP_DIR" >/dev/null 2>&1 || true
fi

if [ -n "$SUMS_DIR" ]; then
  if [ -f "${SUMS_DIR}/SHA256SUMS" ]; then
    cp "${SUMS_DIR}/SHA256SUMS" "${VERIFY_DIR}/SHA256SUMS"
  fi
  if [ -f "${SUMS_DIR}/FINGERPRINT" ]; then
    cp "${SUMS_DIR}/FINGERPRINT" "${VERIFY_DIR}/FINGERPRINT"
  fi
  if [ -f "${SUMS_DIR}/BLAKE2BSUMS" ]; then
    cp "${SUMS_DIR}/BLAKE2BSUMS" "${VERIFY_DIR}/BLAKE2BSUMS"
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
  printf 'Double-click Arc Node Installer to start. Terminal opens and runs the\n'
  printf 'install script, which downloads and verifies Bitcoin Knots and\n'
  printf 'ratum-gateway.\n\n'
  printf 'This disk image is currently unsigned and not notarized.\n\n'
  printf 'Hash Security Fingerprint (install.sh): %s\n' "${INSTALL_FP:-see Verify/FINGERPRINT}"
  printf 'SHA-256 (install.sh): %s\n\n' "${INSTALL_SHA:-see Verify/SHA256SUMS}"
  printf 'Verify before running:\n'
  printf '  1. Compare the fingerprint above with arcxbt.com or the GitHub Release.\n'
  printf '  2. In Terminal: shasum -a 256 install.sh\n'
  printf '  3. Confirm the digest matches Verify/SHA256SUMS from the same release.\n\n'
  printf 'Gatekeeper (unsigned download):\n'
  printf '  - Right-click ArcNodeInstaller.dmg and choose Open, then confirm.\n'
  printf '  - If macOS still blocks it: System Settings -> Privacy & Security -> Open Anyway.\n'
  printf '  - Or clear quarantine: xattr -dr com.apple.quarantine ArcNodeInstaller.dmg\n'
  printf '  - Then double-click Arc Node Installer (right-click -> Open the first time).\n\n'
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
