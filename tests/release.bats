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
