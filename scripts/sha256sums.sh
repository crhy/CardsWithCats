#!/bin/bash
# Emit a SHA256SUMS manifest for the CI release artifacts, so anyone can verify
# the unsigned/debug downloads published with a GitHub Release. One sha256sum
# line per regular file, with the path RELATIVE to the dist directory so that
# `sha256sum -c SHA256SUMS` works from inside it. Skips the manifest itself and
# sorts by path for a deterministic result. Coreutils + find only.
set -euo pipefail

dist="${1:-./dist}"

cd "$dist"
find . -type f ! -name SHA256SUMS -printf '%P\0' \
  | sort -z \
  | xargs -0 --no-run-if-empty sha256sum --
