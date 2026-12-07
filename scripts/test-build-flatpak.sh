#!/bin/bash
# Offline test for the Cards With Cats flatpak packaging inputs. The standalone
# scripts/build-flatpak.sh (the local twin of CI's flatpak jobs) and the
# flatpak/io.github.crhy.CardsWithCats.yml manifest must agree on the app id
# and on the three assets they install ($APP_ID.desktop, $APP_ID.metainfo.xml,
# $APP_ID.png); a silent app-id rename or a dropped asset only breaks the
# bundle when someone runs the build. This test asserts the real checkout
# agrees, then tampers copies under build/ and asserts each mismatch is
# detected. No flatpak-builder, no network: bash + coreutils + grep only,
# runs as a normal user under build/, no sudo.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"

APP_ID=io.github.crhy.CardsWithCats

work="$repo/build/flatpak-packaging-test.$$"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

check_packaging() {
  local root="$1"
  local manifest="$root/flatpak/$APP_ID.yml"
  local builder="$root/scripts/build-flatpak.sh"

  # (a) the manifest and the three asset files exist next to it
  if [ ! -f "$manifest" ]; then
    echo "missing flatpak/$APP_ID.yml under $root" >&2
    return 1
  fi
  local asset
  for asset in "$APP_ID.desktop" "$APP_ID.metainfo.xml" "$APP_ID.png"; do
    if [ ! -f "$root/flatpak/$asset" ]; then
      echo "missing flatpak asset $asset under $root" >&2
      return 1
    fi
  done
  if [ ! -f "$builder" ]; then
    echo "missing scripts/build-flatpak.sh under $root" >&2
    return 1
  fi

  # (b) the app id: manifest app-id, metainfo <id> and the .desktop base name
  #     (checked by its exact file name in (a)) all equal APP_ID
  if ! grep -qxF "app-id: $APP_ID" "$manifest"; then
    echo "manifest app-id is not $APP_ID" >&2
    return 1
  fi
  if ! grep -qF "<id>$APP_ID</id>" "$root/flatpak/$APP_ID.metainfo.xml"; then
    echo "metainfo <id> is not $APP_ID" >&2
    return 1
  fi

  # (c) the manifest's build-commands install the same three assets, with the
  #     full 128x128 icon path
  if ! grep -qF "install -Dm644 $APP_ID.desktop" "$manifest"; then
    echo "manifest build-commands do not install $APP_ID.desktop" >&2
    return 1
  fi
  if ! grep -qF "install -Dm644 $APP_ID.metainfo.xml" "$manifest"; then
    echo "manifest build-commands do not install $APP_ID.metainfo.xml" >&2
    return 1
  fi
  if ! grep -qF "install -Dm644 $APP_ID.png /app/share/icons/hicolor/128x128/apps/$APP_ID.png" "$manifest"; then
    echo "manifest build-commands do not install $APP_ID.png under 128x128/apps" >&2
    return 1
  fi

  # (d) build-flatpak.sh's APP_ID and the asset filenames it installs match
  if ! grep -qxF "APP_ID=$APP_ID" "$builder"; then
    echo "scripts/build-flatpak.sh APP_ID is not $APP_ID" >&2
    return 1
  fi
  local asset_ref
  for asset_ref in '$APP_ID.desktop' '$APP_ID.metainfo.xml' '$APP_ID.png'; do
    if ! grep -qF "flatpak/$asset_ref" "$builder"; then
      echo "scripts/build-flatpak.sh does not install flatpak/$asset_ref" >&2
      return 1
    fi
  done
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

# Fresh copy of the packaging inputs to tamper with.
stage() {
  rm -rf "$work/pkg"
  mkdir -p "$work/pkg/flatpak" "$work/pkg/scripts"
  cp -a "$repo/flatpak/." "$work/pkg/flatpak/"
  cp "$repo/scripts/build-flatpak.sh" "$work/pkg/scripts/build-flatpak.sh"
}

# The real checkout must pass as-is.
check_packaging "$repo"

# Tamper 1: a dropped asset file (the icon goes away) must fail.
stage
rm "$work/pkg/flatpak/$APP_ID.png"
if check_packaging "$work/pkg" 2>/dev/null; then
  echo "FAIL: dropped flatpak/$APP_ID.png not detected" >&2
  exit 1
fi

# Tamper 2: a renamed id in the metainfo must fail.
stage
rewrite "<id>$APP_ID</id>" "<id>io.github.crhy.RenamedCats</id>" \
  "$repo/flatpak/$APP_ID.metainfo.xml" "$work/pkg/flatpak/$APP_ID.metainfo.xml"
if check_packaging "$work/pkg" 2>/dev/null; then
  echo "FAIL: renamed metainfo <id> not detected" >&2
  exit 1
fi

# Tamper 3: a renamed id in the manifest app-id must fail.
stage
rewrite "app-id: $APP_ID" "app-id: com.example.RenamedCats" \
  "$repo/flatpak/$APP_ID.yml" "$work/pkg/flatpak/$APP_ID.yml"
if check_packaging "$work/pkg" 2>/dev/null; then
  echo "FAIL: renamed manifest app-id not detected" >&2
  exit 1
fi

# Tamper 4: the manifest dropping the icon install must fail.
stage
rewrite "install -Dm644 $APP_ID.png /app/share/icons/hicolor/128x128/apps/$APP_ID.png" "" \
  "$repo/flatpak/$APP_ID.yml" "$work/pkg/flatpak/$APP_ID.yml"
if check_packaging "$work/pkg" 2>/dev/null; then
  echo "FAIL: manifest dropping the $APP_ID.png install not detected" >&2
  exit 1
fi

# Tamper 5: a renamed APP_ID in build-flatpak.sh must fail.
stage
rewrite "APP_ID=$APP_ID" "APP_ID=io.github.crhy.RenamedCats" \
  "$repo/scripts/build-flatpak.sh" "$work/pkg/scripts/build-flatpak.sh"
if check_packaging "$work/pkg" 2>/dev/null; then
  echo "FAIL: renamed scripts/build-flatpak.sh APP_ID not detected" >&2
  exit 1
fi

echo "PASS: flatpak packaging inputs agree and all five tampers are detected"
