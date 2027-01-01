#!/usr/bin/env bats
# tests/release.bats — Next-tag helper for the official installer release workflow.

setup() {
  REPO_ROOT="$(CDPATH='' cd -- "${BATS_TEST_DIRNAME}/.." && pwd -P)"
}

@test "next-release-tag increments the latest stable patch" {
  TAG_REPO="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-tag.XXXXXX")"
  git -C "$TAG_REPO" init -q
  git -C "$TAG_REPO" config user.email "ci@example.com"
  git -C "$TAG_REPO" config user.name "CI"
  printf 'seed\n' > "${TAG_REPO}/README"
  git -C "$TAG_REPO" add README
  git -C "$TAG_REPO" commit -q -m "seed"
  git -C "$TAG_REPO" tag v1.0.4
  git -C "$TAG_REPO" tag v1.0.5
  git -C "$TAG_REPO" tag v1.0.0-rc.1
  cp "${REPO_ROOT}/scripts/next-release-tag.sh" "${TAG_REPO}/next-release-tag.sh"
  run bash -c "cd \"$TAG_REPO\" && bash ./next-release-tag.sh"
  rm -rf "$TAG_REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "v1.0.6" ]
}

@test "next-release-tag increments an explicit predecessor" {
  run bash "${REPO_ROOT}/scripts/next-release-tag.sh" --from v1.0.5
  [ "$status" -eq 0 ]
  [ "$output" = "v1.0.6" ]
}

@test "next-release-tag rejects a non-stable tag" {
  run bash "${REPO_ROOT}/scripts/next-release-tag.sh" --from v1.0.0-rc.1
  [ "$status" -ne 0 ]
}

@test "render-release-notes uses buildquietly11 links and never references johanf11" {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/arcxbt-notes.XXXXXX")"
  DIST_DIR="${WORK}/dist"
  OUT_MD="${WORK}/release_notes.md"

  bash "${REPO_ROOT}/scripts/bundle.sh" --version "1.0.9" --out "$DIST_DIR" >/dev/null
  printf 'fake-dmg-content-for-notes-test\n' > "${DIST_DIR}/ArcNodeInstaller.dmg"
  bash "${REPO_ROOT}/scripts/record-asset.sh" --dir "$DIST_DIR" --file "${DIST_DIR}/ArcNodeInstaller.dmg" >/dev/null

  run bash "${REPO_ROOT}/scripts/render-release-notes.sh" \
    --tag "v1.0.9" \
    --dir "$DIST_DIR" \
    --signed "false" \
    --out "$OUT_MD"
  [ "$status" -eq 0 ]
  [ -s "$OUT_MD" ]

  grep -F '## Arc Node Installer `v1.0.9` (XBT Blake2b)' "$OUT_MD" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/download/v1.0.9/install.sh' "$OUT_MD" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/download/v1.0.9/ArcNodeInstaller.dmg' "$OUT_MD" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg' "$OUT_MD" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/download/v1.0.9/FINGERPRINT' "$OUT_MD" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/download/v1.0.9/SHA256SUMS' "$OUT_MD" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/download/v1.0.9/BLAKE2BSUMS' "$OUT_MD" >/dev/null
  grep -F 'xattr -dr com.apple.quarantine ArcNodeInstaller.dmg' "$OUT_MD" >/dev/null
  grep -F 'Open Anyway' "$OUT_MD" >/dev/null
  ! grep -Fi 'johanf11' "$OUT_MD"
  BAD_URLS="$(grep -Eo 'https://github\.com/[^[:space:]`)"]+' "$OUT_MD" | grep -Ev '^https://github\.com/buildquietly11/arc-node-installer/releases/' || true)"
  [ -z "$BAD_URLS" ]

  run bash "${REPO_ROOT}/scripts/render-release-notes.sh" \
    --tag "v1.0.9" \
    --dir "$DIST_DIR" \
    --signed "true"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -F 'Detached GPG signature attached as `BLAKE2BSUMS.asc`.' >/dev/null

  rm -rf "$WORK"
}

@test "release workflow and public install docs never point download links at johanf11" {
  ! grep -Fi 'johanf11' "${REPO_ROOT}/.github/workflows/release.yml"
  ! grep -Fi 'johanf11' "${REPO_ROOT}/README.md"
  ! grep -Fi 'johanf11' "${REPO_ROOT}/SECURITY.md"
  grep -F 'buildquietly11/arc-node-installer' "${REPO_ROOT}/.github/workflows/release.yml" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg' "${REPO_ROOT}/README.md" >/dev/null
  grep -F 'https://github.com/buildquietly11/arc-node-installer/releases/latest/download/ArcNodeInstaller.dmg' "${REPO_ROOT}/SECURITY.md" >/dev/null
}
