#!/bin/bash
# Offline test for the Cards With Cats release-checksum WORKFLOW wiring. The
# release job in .github/workflows/release.yml is the ONLY place that writes
# and verifies the SHA256SUMS published with a GitHub Release, yet the checksum
# helper's own self-test (scripts/test-sha256sums.sh) only ever ran in ci.yml on
# push. So a regression in the release job's steps, an artifact step that
# silently uploads nothing, or a platform missing from the release job's needs:
# ships a corrupt or incomplete manifest to the Release, and the fleet's
# release-checksum tasks (f272/f275/f287) are the first to notice. This guard
# pins the wiring itself against the real checkout, then tampers copies of the
# workflows under build/ and asserts each break is detected. No flutter, no
# network, no sudo: bash + coreutils + grep only, run as a normal user.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"

work="$repo/build/release-checksum-wiring-test.$$"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

check_wiring() {
  local root="$1"
  local ci="$root/.github/workflows/ci.yml"
  local release="$root/.github/workflows/release.yml"

  if [ ! -f "$ci" ]; then
    echo "missing .github/workflows/ci.yml under $root" >&2
    return 1
  fi
  if [ ! -f "$release" ]; then
    echo "missing .github/workflows/release.yml under $root" >&2
    return 1
  fi

  # (a) release.yml runs the checksum self-test AND that step's line comes
  #     BEFORE the step that writes the published manifest. A guard after the
  #     manifest is worthless: the manifest is already shipped by then.
  local guard_line manifest_line
  guard_line=$(grep -nF 'run: bash scripts/test-sha256sums.sh' "$release" | head -1 | cut -d: -f1 || true)
  manifest_line=$(grep -nF 'bash scripts/sha256sums.sh dist' "$release" | head -1 | cut -d: -f1 || true)
  if [ -z "$guard_line" ]; then
    echo "release.yml never runs bash scripts/test-sha256sums.sh" >&2
    return 1
  fi
  if [ -z "$manifest_line" ]; then
    echo "release.yml never runs bash scripts/sha256sums.sh dist" >&2
    return 1
  fi
  if [ "$guard_line" -ge "$manifest_line" ]; then
    echo "release.yml checksum guard (line $guard_line) is not before the manifest write (line $manifest_line)" >&2
    return 1
  fi

  # (b) the release job verifies the manifest before publishing it.
  if ! grep -qF 'sha256sum -c SHA256SUMS' "$release"; then
    echo "release.yml never verifies the manifest with sha256sum -c SHA256SUMS" >&2
    return 1
  fi

  # (c) EVERY upload-artifact step in BOTH workflows carries if-no-files-found:
  #     error in its own with: block (count them: 7 + 7). A step without it
  #     uploads nothing silently and the manifest quietly misses a platform.
  #     The flag is the last line of each with: block, so it always falls within
  #     the four lines after that step's uses: line; grepping -A4 per step pairs
  #     every flag with the step that owns it.
  local f artifacts flagged
  for f in "$ci" "$release"; do
    artifacts=$(grep -c 'uses: actions/upload-artifact@v4' "$f" || true)
    flagged=$(grep -A4 -h 'uses: actions/upload-artifact@v4' "$f" | grep -c 'if-no-files-found: error' || true)
    if [ "$artifacts" -ne 7 ]; then
      echo "$f has $artifacts actions/upload-artifact@v4 steps, expected 7" >&2
      return 1
    fi
    if [ "$flagged" -ne "$artifacts" ]; then
      echo "$f has $artifacts upload-artifact steps but only $flagged carry if-no-files-found: error" >&2
      return 1
    fi
  done

  # (d) the release job's needs: list equals EXACTLY the set of release.yml job
  #     names other than release. A new job missing from needs: never feeds the
  #     manifest; a stale name fails the run, so pin the exact set.
  local job_names needs_names
  job_names=$(sed -n '/^jobs:/,$p' "$release" | grep -E '^  [A-Za-z0-9_]+:$' | sed -E 's/^  ([A-Za-z0-9_]+):$/\1/' | grep -v '^release$' | sort -u || true)
  needs_names=$(grep -E '^    needs: \[' "$release" | sed -E 's/^ *needs: \[//; s/\][ ]*$//; s/, */\n/g' | grep -v '^$' | sort -u || true)
  if [ -z "$job_names" ] || [ -z "$needs_names" ]; then
    echo "$release has no release-job needs: set or no job names" >&2
    return 1
  fi
  if [ "$job_names" != "$needs_names" ]; then
    echo "$release release-job needs: ($needs_names) is not exactly its other jobs ($job_names)" >&2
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

# Fresh copy of the two workflows to tamper with.
stage() {
  rm -rf "$work/pkg"
  mkdir -p "$work/pkg/.github/workflows"
  cp "$repo/.github/workflows/ci.yml" "$work/pkg/.github/workflows/ci.yml"
  cp "$repo/.github/workflows/release.yml" "$work/pkg/.github/workflows/release.yml"
}

# The real checkout must pass as-is.
check_wiring "$repo"

# Tamper 1: deleting the checksum guard step from the release job must fail.
stage
sed -e '/- run: bash scripts\/test-sha256sums\.sh/d' \
  "$repo/.github/workflows/release.yml" > "$work/pkg/.github/workflows/release.yml"
if check_wiring "$work/pkg" 2>/dev/null; then
  echo "FAIL: release.yml checksum guard step deleted, drift not detected" >&2
  exit 1
fi

# Tamper 2: moving the checksum guard step after the manifest write must fail.
stage
sed -e '/- run: bash scripts\/test-sha256sums\.sh/d' \
  -e 's#\(run: bash scripts/sha256sums\.sh dist.*\)#\1\n      - run: bash scripts/test-sha256sums.sh#' \
  "$repo/.github/workflows/release.yml" > "$work/pkg/.github/workflows/release.yml"
if check_wiring "$work/pkg" 2>/dev/null; then
  echo "FAIL: release.yml checksum guard moved after the manifest step, drift not detected" >&2
  exit 1
fi

# Tamper 3: an artifact step dropping if-no-files-found: error must fail.
stage
sed -e '0,/if-no-files-found: error/{/if-no-files-found: error/d}' \
  "$repo/.github/workflows/release.yml" > "$work/pkg/.github/workflows/release.yml"
if check_wiring "$work/pkg" 2>/dev/null; then
  echo "FAIL: an upload-artifact step without if-no-files-found: error not detected" >&2
  exit 1
fi

# Tamper 4: a release.yml job added but missing from the release job's needs:
# must fail (it never contributes to the manifest).
stage
rewrite '  release:' '  extra:
    name: Extra (never published)
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
  release:' \
  "$repo/.github/workflows/release.yml" "$work/pkg/.github/workflows/release.yml"
if check_wiring "$work/pkg" 2>/dev/null; then
  echo "FAIL: a release.yml job missing from the release job needs: not detected" >&2
  exit 1
fi

echo "PASS: release checksum wiring is pinned and all four tampers are detected"
