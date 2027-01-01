#!/usr/bin/env bash
# scripts/release-next.sh — Official Arc Node Installer release workflow.
# 1. Choose the next stable tag after the last release
# 2. Rebuild local hash manifests for that version
# 3. Push the annotated tag so Release + mirror workflows run
# 4. Wait for johanf11 and buildquietly11 releases
# 5. Verify downloads, checksums, fingerprint, and arcxbt.com docs
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.

set -euo pipefail

_usage() {
  cat <<'EOF_USAGE'
Usage: bash scripts/release-next.sh [--dry-run] [--verify-only] [--tag <vX.Y.Z>]

Options:
  --dry-run       Print the next tag and planned steps without pushing
  --verify-only   Skip tagging and only verify the given or latest release
  --tag <vX.Y.Z>  Release this exact tag instead of incrementing the last one
  -h, --help      Show this help message
EOF_USAGE
}

_die() {
  printf '[release-next][ERROR] %s\n' "$1" >&2
  exit 1
}

_log() {
  printf '[release-next] %s\n' "$1"
}

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)"
REPO_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd -P)"
DRY_RUN=0
VERIFY_ONLY=0
TAG_NAME=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --verify-only)
      VERIFY_ONLY=1
      shift
      ;;
    --tag)
      [ "$#" -ge 2 ] || _die "Missing value for --tag"
      TAG_NAME="$2"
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

cd "$REPO_ROOT"

if [ "$VERIFY_ONLY" -eq 1 ]; then
  if [ -n "$TAG_NAME" ]; then
    bash "${SCRIPT_DIR}/verify-release.sh" --tag "$TAG_NAME"
  else
    bash "${SCRIPT_DIR}/verify-release.sh"
  fi
  exit 0
fi

if [ -z "$TAG_NAME" ]; then
  TAG_NAME="$(bash "${SCRIPT_DIR}/next-release-tag.sh")"
fi

printf '%s' "$TAG_NAME" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' \
  || _die "Tag '${TAG_NAME}' is not a stable vMAJOR.MINOR.PATCH tag."

if git rev-parse -q --verify "refs/tags/${TAG_NAME}" >/dev/null; then
  _die "Tag ${TAG_NAME} already exists."
fi

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$BRANCH" = "main" ] || _die "Release from main only (current branch: ${BRANCH})."

if [ -n "$(git status --porcelain)" ]; then
  _die "Working tree is dirty. Commit or stash changes before releasing."
fi

VERSION="${TAG_NAME#v}"
_log "Last stable release is the predecessor of ${TAG_NAME}."
_log "Rebuilding local hash manifests for ${VERSION}."
bash "${SCRIPT_DIR}/bundle.sh" --version "$VERSION"
(
  cd "${REPO_ROOT}/dist"
  if command -v b2sum >/dev/null 2>&1; then
    b2sum -l 256 -c BLAKE2BSUMS
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c SHA256SUMS
  else
    shasum -a 256 -c SHA256SUMS
  fi
  grep -F "install.sh" FINGERPRINT >/dev/null
)
_log "Local install.sh hashes and fingerprint rebuilt. The Release workflow rebuilds these and adds the DMG."

if [ "$DRY_RUN" -eq 1 ]; then
  _log "Dry run: would tag ${TAG_NAME} on $(git rev-parse --short HEAD) and push origin ${TAG_NAME}."
  exit 0
fi

git tag -a "$TAG_NAME" -m "Release ${TAG_NAME}

Follows the previous stable installer release. Rebuilds SHA256SUMS, BLAKE2BSUMS, FINGERPRINT, and checksums.json, publishes ArcNodeInstaller.dmg, and mirrors the tag to buildquietly11/arc-node-installer."
git push origin "$TAG_NAME"
_log "Pushed ${TAG_NAME}. Waiting for Release and official mirror."

_wait_for_release() {
  repo="$1"
  attempts=0
  while [ "$attempts" -lt 60 ]; do
    if curl -fsSL --max-time 20 "https://api.github.com/repos/${repo}/releases/tags/${TAG_NAME}" \
      | grep -F '"ArcNodeInstaller.dmg"' >/dev/null; then
      _log "${repo} published ${TAG_NAME} with ArcNodeInstaller.dmg."
      return 0
    fi
    attempts=$((attempts + 1))
    sleep 15
  done
  _die "Timed out waiting for ${repo} ${TAG_NAME} to publish ArcNodeInstaller.dmg."
}

_wait_for_release "johanf11/arc-node-installer"
_wait_for_release "buildquietly11/arc-node-installer"
bash "${SCRIPT_DIR}/verify-release.sh" --tag "$TAG_NAME"
_log "Release ${TAG_NAME} is complete."
