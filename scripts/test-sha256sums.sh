#!/bin/bash
# Offline test for scripts/sha256sums.sh. Builds a throwaway dist/ fixture under
# build/ with two files in two subdirectories, generates a manifest, and asserts
# that `sha256sum -c SHA256SUMS` passes from inside dist. Then it tampers one
# file's contents and asserts the same check now fails. Pure bash + coreutils:
# no dart/flutter, no network, runs as a normal user under build/, no sudo.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"
helper="$here/sha256sums.sh"

work="$repo/build/sha256sums-test.$$"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

dist="$work/dist"
mkdir -p "$dist/sub1" "$dist/sub2"
printf 'alpha contents\n'  > "$dist/sub1/alpha.txt"
printf 'beta contents\n'   > "$dist/sub2/beta.txt"

# Generate the manifest the same way the release job does.
bash "$helper" "$dist" > "$dist/SHA256SUMS"

# The manifest must be self-consistent: verification passes from inside dist.
if ! (cd "$dist" && sha256sum -c SHA256SUMS > /dev/null); then
  echo "FAIL: sha256sum -c SHA256SUMS failed on an untouched fixture" >&2
  exit 1
fi

# Tamper with one artifact's contents without touching the manifest.
printf 'TAMPERED contents\n' > "$dist/sub1/alpha.txt"

# Now verification must fail (non-zero exit).
if (cd "$dist" && sha256sum -c SHA256SUMS > /dev/null 2>&1); then
  echo "FAIL: sha256sum -c SHA256SUMS passed on a tampered fixture" >&2
  exit 1
fi

echo "PASS: sha256sums.sh manifest verifies clean and rejects tampering"
