#!/usr/bin/env bats
# tests/release.bats — Next-tag helper for the official installer release workflow.

setup() {
  REPO_ROOT="$(CDPATH='' cd -- "${BATS_TEST_DIRNAME}/.." && pwd -P)"
}

@test "next-release-tag increments the latest stable patch" {
  run bash "${REPO_ROOT}/scripts/next-release-tag.sh"
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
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
