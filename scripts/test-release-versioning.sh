#!/bin/bash
# Offline test for the Cards With Cats app-version sources. The version an
# installed Flatpak reports is written by hand in three places at once:
# pubspec.yaml's single `version: BASE+BUILD` line (line 18), the newest
# <release version="BASE" date="D" type="stable"> in the flatpak metainfo, and
# the first `## BASE` heading in CHANGELOG.md (what GitHub Pages shows users).
# android/app/build.gradle and ios/Runner/Info.plist take versionCode/
# versionName from flutter's generated properties, so only these three
# hand-written copies can drift: a release that bumps pubspec.yaml but forgets
# the metainfo <release> list ships an app whose Appstream metadata names the
# wrong version (appstreamcli validate never compares versions), and the
# CHANGELOG tells a different story than the binary. This guard pins the three
# against each other in the real checkout, then tampers copies under build/
# and asserts each drift is detected. No dart, no flutter, no network, no
# sudo: bash + coreutils + grep/sed only, run as a normal user.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"

APP_ID=io.github.crhy.CardsWithCats

work="$repo/build/release-versioning-test.$$"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

check_versions() {
  local root="$1"
  local pubspec="$root/pubspec.yaml"
  local changelog="$root/CHANGELOG.md"
  local metainfo="$root/flatpak/$APP_ID.metainfo.xml"
  local ci="$root/.github/workflows/ci.yml"

  local f
  for f in "$pubspec" "$changelog" "$metainfo" "$ci"; do
    if [ ! -f "$f" ]; then
      echo "missing $f under $root" >&2
      return 1
    fi
  done

  # (a) pubspec.yaml carries exactly one `version: BASE+BUILD` line; it is the
  #     single source of truth for the app version.
  local version_count pubspec_version base build
  version_count=$(grep -cE '^version: [0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$' "$pubspec" || true)
  if [ "$version_count" -ne 1 ]; then
    echo "pubspec.yaml has $version_count 'version: BASE+BUILD' lines, expected exactly 1" >&2
    return 1
  fi
  pubspec_version=$(grep -E '^version: [0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$' "$pubspec" | head -1 | sed -E 's/^version: //')
  base=${pubspec_version%+*}
  build=${pubspec_version##*+}

  # (b) the metainfo <release> entries: one line each, version/date/type parsed
  #     into lists in file order (newest first).
  local releases=( ) met_versions=( ) met_dates=( ) met_types=( )
  local release_line
  while IFS= read -r release_line; do
    releases+=( "$release_line" )
    met_versions+=( "$(sed -E 's/.*version="([^"]*)".*/\1/' <<< "$release_line")" )
    met_dates+=( "$(sed -E 's/.*date="([^"]*)".*/\1/' <<< "$release_line")" )
    met_types+=( "$(sed -E 's/.*type="([^"]*)".*/\1/' <<< "$release_line")" )
  done < <(grep -oE '<release [^>]*>' "$metainfo" || true)
  if [ "${#releases[@]}" -lt 1 ]; then
    echo "metainfo has no <release version=... date=... type=...> entries under $root" >&2
    return 1
  fi

  # (c) the newest metainfo release equals the pubspec BASE, and the top entry
  #     matches it once more (belt and braces).
  if [ "${met_versions[0]}" != "$base" ]; then
    echo "newest metainfo release ${met_versions[0]} != pubspec base $base" >&2
    return 1
  fi
  if [ "${met_versions[0]}" != "$base" ]; then
    echo "top metainfo entry ${met_versions[0]} != pubspec base $base" >&2
    return 1
  fi

  # (d) the first `## X.Y.Z` heading in CHANGELOG.md equals the same BASE.
  local headings first_heading
  headings=$(grep -E '^## [0-9]+\.[0-9]+\.[0-9]+$' "$changelog" | sed -E 's/^## //' || true)
  if [ -z "$headings" ]; then
    echo "CHANGELOG.md has no '## X.Y.Z' headings under $root" >&2
    return 1
  fi
  first_heading=$(head -1 <<< "$headings")
  if [ "$first_heading" != "$base" ]; then
    echo "top CHANGELOG heading $first_heading != pubspec base $base" >&2
    return 1
  fi

  # (e) the metainfo release list and the CHANGELOG headings are the SAME
  #     versions in the SAME order: count equal and list equal.
  if [ "${#met_versions[@]}" -ne "$(wc -l <<< "$headings")" ]; then
    echo "metainfo has ${#met_versions[@]} releases but CHANGELOG has $(wc -l <<< "$headings") '## X.Y.Z' headings" >&2
    return 1
  fi
  if [ "$(printf '%s\n' "${met_versions[@]}")" != "$headings" ]; then
    echo "metainfo releases ($(printf '%s ' "${met_versions[@]}")) are not the CHANGELOG headings ($(printf '%s ' $headings)) in the same order" >&2
    return 1
  fi

  # (f) the metainfo versions are strictly descending.
  local i prev cur
  for ((i = 1; i < ${#met_versions[@]}; i++)); do
    prev=${met_versions[i-1]}
    cur=${met_versions[i]}
    if [ "$prev" = "$cur" ] || [ "$(printf '%s\n%s\n' "$prev" "$cur" | sort -V | head -1)" != "$cur" ]; then
      echo "metainfo releases are not strictly descending: $prev is not above $cur" >&2
      return 1
    fi
  done

  # (g) every metainfo release has an ISO YYYY-MM-DD date, the dates are
  #     non-increasing top to bottom, and every entry is type="stable".
  for ((i = 0; i < ${#releases[@]}; i++)); do
    if ! grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' <<< "${met_dates[i]}"; then
      echo "metainfo release ${met_versions[i]} has a non-ISO date '${met_dates[i]}'" >&2
      return 1
    fi
    if [ "${met_types[i]}" != "stable" ]; then
      echo "metainfo release ${met_versions[i]} is type='${met_types[i]}', not stable" >&2
      return 1
    fi
    if (( i > 0 )) && [[ "${met_dates[i-1]}" < "${met_dates[i]}" ]]; then
      echo "metainfo dates increase: ${met_dates[i-1]} (${met_versions[i-1]}) before ${met_dates[i]} (${met_versions[i]})" >&2
      return 1
    fi
  done

  # (h) the guard's own `- run:` line exists in ci.yml: a guard nobody runs is
  #     the bug it guards (cf. f301/f302).
  if ! grep -qF 'run: bash scripts/test-release-versioning.sh' "$ci"; then
    echo "ci.yml never runs bash scripts/test-release-versioning.sh" >&2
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

# Fresh copy of the three version sources plus ci.yml to tamper with.
stage() {
  rm -rf "$work/pkg"
  mkdir -p "$work/pkg/flatpak" "$work/pkg/.github/workflows"
  cp "$repo/pubspec.yaml" "$work/pkg/pubspec.yaml"
  cp "$repo/CHANGELOG.md" "$work/pkg/CHANGELOG.md"
  cp "$repo/flatpak/$APP_ID.metainfo.xml" "$work/pkg/flatpak/$APP_ID.metainfo.xml"
  cp "$repo/.github/workflows/ci.yml" "$work/pkg/.github/workflows/ci.yml"
}

# The real checkout must pass as-is.
check_versions "$repo"

# Reference values straight from the real checkout, for the tampers below
# (check_versions' own copies are locals).
base=$(grep -E '^version: [0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$' "$repo/pubspec.yaml" | head -1 | sed -E 's/^version: ([^+]*)\+.*/\1/')
build=$(grep -E '^version: [0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$' "$repo/pubspec.yaml" | head -1 | sed -E 's/^version: [^+]*\+(.*)$/\1/')
met_versions=( $(grep -oE '<release [^>]*>' "$repo/flatpak/$APP_ID.metainfo.xml" | sed -E 's/.*version="([^"]*)".*/\1/') )
met_dates=( $(grep -oE '<release [^>]*>' "$repo/flatpak/$APP_ID.metainfo.xml" | sed -E 's/.*date="([^"]*)".*/\1/') )

# Tamper 1: bumping only the pubspec base (a release that forgets the metainfo
# and CHANGELOG) must fail.
stage
rewrite "version: $base+$build" "version: ${base%.*}.$(( ${base##*.} + 1 ))+$build" \
  "$repo/pubspec.yaml" "$work/pkg/pubspec.yaml"
if check_versions "$work/pkg" 2>/dev/null; then
  echo "FAIL: pubspec base bumped alone ($base -> ${base%.*}.$(( ${base##*.} + 1 ))) not detected" >&2
  exit 1
fi

# Tamper 2: deleting the newest metainfo <release> entry must fail.
stage
sed -e "/<release version=\"${met_versions[0]}\"/,/<\/release>/d" \
  "$repo/flatpak/$APP_ID.metainfo.xml" > "$work/pkg/flatpak/$APP_ID.metainfo.xml"
if check_versions "$work/pkg" 2>/dev/null; then
  echo "FAIL: newest metainfo release ${met_versions[0]} deleted, drift not detected" >&2
  exit 1
fi

# Tamper 3: a CHANGELOG heading the metainfo does not have must fail (the
# top heading and the newest metainfo entry still agree, so only the
# list-count check can notice).
stage
printf '## 10.99.98\n\n- phantom entry the metainfo does not name\n' >> "$work/pkg/CHANGELOG.md"
if check_versions "$work/pkg" 2>/dev/null; then
  echo "FAIL: phantom CHANGELOG heading 10.99.98 not detected" >&2
  exit 1
fi

# Tamper 4: swapping two metainfo dates so they increase must fail.
stage
rewrite "<release version=\"${met_versions[0]}\" date=\"${met_dates[0]}\"" \
  "<release version=\"${met_versions[0]}\" date=\"${met_dates[1]}\"" \
  "$repo/flatpak/$APP_ID.metainfo.xml" "$work/pkg/.tmp-metainfo"
rewrite "<release version=\"${met_versions[1]}\" date=\"${met_dates[1]}\"" \
  "<release version=\"${met_versions[1]}\" date=\"${met_dates[0]}\"" \
  "$work/pkg/.tmp-metainfo" "$work/pkg/flatpak/$APP_ID.metainfo.xml"
if check_versions "$work/pkg" 2>/dev/null; then
  echo "FAIL: metainfo dates ${met_dates[0]}/${met_dates[1]} swapped to increase, drift not detected" >&2
  exit 1
fi

# Tamper 5: deleting the guard's own wiring line from ci.yml must fail.
stage
sed -e '/- run: bash scripts\/test-release-versioning\.sh/d' \
  "$repo/.github/workflows/ci.yml" > "$work/pkg/.github/workflows/ci.yml"
if check_versions "$work/pkg" 2>/dev/null; then
  echo "FAIL: guard's own ci.yml wiring step deleted, drift not detected" >&2
  exit 1
fi

echo "PASS: the app version is pinned across pubspec/metainfo/CHANGELOG and all five tampers are detected"
