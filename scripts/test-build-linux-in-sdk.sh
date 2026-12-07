#!/bin/bash
# Offline test for the Cards With Cats Linux-in-SDK build inputs. The standalone
# scripts/build-linux-in-sdk.sh builds the Flutter Linux bundle inside the
# org.freedesktop.Sdk sandbox, so its SDK_VERSION default must equal the
# org.freedesktop.Sdk//<ver> pin the flatpak jobs install in BOTH workflows,
# and the bundle it prints must keep the build/linux/x64/<mode>/bundle layout
# the CI linux jobs upload. The SDK script runs in ZERO workflow run: step, so
# nothing else catches a silent version drift or moved bundle path. This test
# asserts the real checkout agrees, then tampers copies under build/ and
# asserts each mismatch is detected. No flatpak, no network, no Flutter:
# bash + coreutils + grep/find only, runs as a normal user under build/, no sudo.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"

work="$repo/build/sdk-build-test.$$"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

check_sdk_build() {
  local root="$1"
  local script="$root/scripts/build-linux-in-sdk.sh"
  local ci="$root/.github/workflows/ci.yml"
  local release="$root/.github/workflows/release.yml"

  # (a) the SDK script exists and runs under bash's strict mode
  if [ ! -f "$script" ]; then
    echo "missing scripts/build-linux-in-sdk.sh under $root" >&2
    return 1
  fi
  if [ ! -f "$ci" ]; then
    echo "missing .github/workflows/ci.yml under $root" >&2
    return 1
  fi
  if [ ! -f "$release" ]; then
    echo "missing .github/workflows/release.yml under $root" >&2
    return 1
  fi
  if ! grep -qxF "set -euo pipefail" "$script"; then
    echo "scripts/build-linux-in-sdk.sh is not set -euo pipefail" >&2
    return 1
  fi

  # (b) one default SDK_VERSION in the SDK script, one org.freedesktop.Sdk//
  #     pin in each workflow, and all three must be the same version: the SDK
  #     sandbox assumes the runtime the flatpak jobs install.
  local script_ver ci_ver release_ver
  script_ver=$(grep -oE 'SDK_VERSION:-[0-9][0-9.]*' "$script" | sed 's/^SDK_VERSION:-//' | sort -u || true)
  ci_ver=$(grep -oE 'org\.freedesktop\.Sdk//[0-9][0-9.]*' "$ci" | sed 's#^org\.freedesktop\.Sdk//##' | sort -u || true)
  release_ver=$(grep -oE 'org\.freedesktop\.Sdk//[0-9][0-9.]*' "$release" | sed 's#^org\.freedesktop\.Sdk//##' | sort -u || true)
  if [ -z "$script_ver" ] || [ "$(printf '%s\n' "$script_ver" | wc -l)" -ne 1 ]; then
    echo "scripts/build-linux-in-sdk.sh does not default exactly one SDK_VERSION" >&2
    return 1
  fi
  if [ -z "$ci_ver" ] || [ "$(printf '%s\n' "$ci_ver" | wc -l)" -ne 1 ]; then
    echo "ci.yml does not install exactly one org.freedesktop.Sdk//<ver>" >&2
    return 1
  fi
  if [ -z "$release_ver" ] || [ "$(printf '%s\n' "$release_ver" | wc -l)" -ne 1 ]; then
    echo "release.yml does not install exactly one org.freedesktop.Sdk//<ver>" >&2
    return 1
  fi
  if [ "$script_ver" != "$ci_ver" ] || [ "$script_ver" != "$release_ver" ]; then
    echo "SDK_VERSION default $script_ver does not match the flatpak SDK pins ci=$ci_ver release=$release_ver" >&2
    return 1
  fi

  # (c) the bundle path the SDK script prints keeps the same
  #     build/linux/x64/<mode>/bundle layout the CI linux jobs upload (only the
  #     build mode may differ: the SDK script builds release, CI uploads debug).
  local layout='build/linux/x64/[A-Za-z0-9][A-Za-z0-9_-]*/bundle'
  local normalize='s#^(build/linux/x64/)[^/]+(/bundle)$#\1*\2#'
  local script_bundle ci_bundle release_bundle
  script_bundle=$(grep -oE "$layout" "$script" | sed -E "$normalize" | sort -u || true)
  ci_bundle=$(grep -oE "$layout" "$ci" | sed -E "$normalize" | sort -u || true)
  release_bundle=$(grep -oE "$layout" "$release" | sed -E "$normalize" | sort -u || true)
  if [ -z "$script_bundle" ] || [ "$(printf '%s\n' "$script_bundle" | wc -l)" -ne 1 ]; then
    echo "scripts/build-linux-in-sdk.sh does not print exactly one build/linux/x64/<mode>/bundle path" >&2
    return 1
  fi
  if [ -z "$ci_bundle" ] || [ -z "$release_bundle" ]; then
    echo "a workflow does not upload a build/linux/x64/<mode>/bundle artifact" >&2
    return 1
  fi
  if [ "$script_bundle" != "$ci_bundle" ] || [ "$script_bundle" != "$release_bundle" ]; then
    echo "SDK bundle layout $script_bundle does not match the CI linux bundle layout ci=$ci_bundle release=$release_bundle" >&2
    return 1
  fi

  # (d) the SDK script runs in ZERO workflow run: step, so this guard is the
  #     only thing keeping its inputs honest; wiring it into CI without
  #     re-reading this test must be a deliberate, reviewed change.
  local run_line='^[[:space:]]*- run:'
  if grep -E "$run_line" "$ci" | grep -qF 'scripts/build-linux-in-sdk.sh'; then
    echo "ci.yml runs scripts/build-linux-in-sdk.sh; this guard was expected to be its only CI hook" >&2
    return 1
  fi
  if grep -E "$run_line" "$release" | grep -qF 'scripts/build-linux-in-sdk.sh'; then
    echo "release.yml runs scripts/build-linux-in-sdk.sh; this guard was expected to be its only CI hook" >&2
    return 1
  fi
}

# Rewrite src into dst with every occurrence of $1 replaced by $2 (bash only).
rewrite() {
  local old="$1" new="$2" src="$3" dst="$4"
  local line out=()
  while IFS= read -r line || [ -n "$line" ]; do
    out+=("${line//${old}/${new}}")
  done < "$src"
  printf '%s\n' "${out[@]}" > "$dst"
}

# Fresh copy of the SDK build inputs to tamper with.
stage() {
  rm -rf "$work/pkg"
  mkdir -p "$work/pkg/scripts" "$work/pkg/.github/workflows"
  cp "$repo/scripts/build-linux-in-sdk.sh" "$work/pkg/scripts/build-linux-in-sdk.sh"
  cp "$repo/.github/workflows/ci.yml" "$work/pkg/.github/workflows/ci.yml"
  cp "$repo/.github/workflows/release.yml" "$work/pkg/.github/workflows/release.yml"
}

# The real checkout must pass as-is.
check_sdk_build "$repo"

# Tamper 1: the SDK script defaulting to another SDK_VERSION must fail.
stage
rewrite 'SDK_VERSION:-25.08' 'SDK_VERSION:-24.08' \
  "$repo/scripts/build-linux-in-sdk.sh" "$work/pkg/scripts/build-linux-in-sdk.sh"
if check_sdk_build "$work/pkg" 2>/dev/null; then
  echo "FAIL: SDK_VERSION default drift from the flatpak SDK pin not detected" >&2
  exit 1
fi

# Tamper 2: a flatpak job bumping the SDK pin in ci.yml without the SDK script must fail.
stage
rewrite 'org.freedesktop.Sdk//25.08' 'org.freedesktop.Sdk//24.08' \
  "$repo/.github/workflows/ci.yml" "$work/pkg/.github/workflows/ci.yml"
if check_sdk_build "$work/pkg" 2>/dev/null; then
  echo "FAIL: ci.yml flatpak SDK pin drift from the SDK_VERSION default not detected" >&2
  exit 1
fi

# Tamper 3: the SDK script moving the bundle out of the CI linux artifact
# layout must fail.
stage
rewrite 'build/linux/x64/release/bundle' 'build/linux/x64/release/staging/bundle' \
  "$repo/scripts/build-linux-in-sdk.sh" "$work/pkg/scripts/build-linux-in-sdk.sh"
if check_sdk_build "$work/pkg" 2>/dev/null; then
  echo "FAIL: SDK bundle path leaving the build/linux/x64/<mode>/bundle layout not detected" >&2
  exit 1
fi

# Tamper 4: a workflow growing a run: step for the SDK script must fail (the
# guard is what keeps its inputs honest, so re-wiring it is a review-time call).
stage
rewrite '- run: bash scripts/test-build-flatpak.sh' \
  '- run: bash scripts/test-build-flatpak.sh
      - run: bash scripts/build-linux-in-sdk.sh' \
  "$repo/.github/workflows/ci.yml" "$work/pkg/.github/workflows/ci.yml"
if check_sdk_build "$work/pkg" 2>/dev/null; then
  echo "FAIL: workflow run: step for scripts/build-linux-in-sdk.sh not detected" >&2
  exit 1
fi

echo "PASS: Linux-in-SDK build inputs agree and all four tampers are detected"
