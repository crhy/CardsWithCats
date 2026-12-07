#!/bin/bash
# Offline test for the Cards With Cats card-asset generator inputs. The
# standalone scripts/make_transparent_cards.py "removes" a white background by
# maximising alpha while keeping the same result drawn on solid white, and its
# inline comments document the exact colour/alpha contract (white -> alpha 0,
# black unchanged, red=1/green=0.5/blue=0.5 -> alpha 0.5). The converter runs
# in ZERO workflow run: step, so nothing catches a silent rewrite of its alpha
# math; the rebuilt cards would only look wrong to a human. This test asserts
# the documented equations are still there, that the converter stays out of
# both workflows' run: steps, that ci.yml's pillow install for this guard is
# runner-safe (PEP 668: --break-system-packages), and then runs the python
# contract test
# (test-make-transparent-cards.py: PIL only, scratch under build/). It
# tampers copies under build/ and asserts each drift is detected. No network,
# no Flutter: bash + coreutils + grep/python with PIL, runs as a normal user
# under build/, no sudo.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"

work="$repo/build/transparent-cards-test.$$"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

check_converter() {
  local root="$1"
  local script="$root/scripts/make_transparent_cards.py"
  local ci="$root/.github/workflows/ci.yml"
  local release="$root/.github/workflows/release.yml"

  # (a) the converter exists, and BOTH workflows exist to check it against.
  if [ ! -f "$script" ]; then
    echo "missing scripts/make_transparent_cards.py under $root" >&2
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

  # (b) the converter runs in ZERO workflow run: step (the guard test below is
  #     what keeps it honest), so wiring it directly into CI must be a
  #     deliberate, reviewed change.
  local run_line='^[[:space:]]*- run:'
  if grep -E "$run_line" "$ci" | grep -qF 'make_transparent_cards.py'; then
    echo "ci.yml runs scripts/make_transparent_cards.py; this guard was expected to be its only CI hook" >&2
    return 1
  fi
  if grep -E "$run_line" "$release" | grep -qF 'make_transparent_cards.py'; then
    echo "release.yml runs scripts/make_transparent_cards.py; this guard was expected to be its only CI hook" >&2
    return 1
  fi

  # (c) the documented colour/alpha contract: the three worked equations in the
  #     converter's comments. A silent rewrite of the alpha math that drops or
  #     rewrites them must fail here, because the python contract test below
  #     only pins the shipped behaviour, not the documented intent.
  if ! grep -qF 'red=1, green=0.5, blue=0.5 => red=1, green=0, blue=0, alpha=0.5' "$script"; then
    echo "scripts/make_transparent_cards.py no longer documents red=1, green=0.5, blue=0.5 => red=1, green=0, blue=0, alpha=0.5" >&2
    return 1
  fi
  if ! grep -qF 'red=1, green=0.5, blue=0.25 => red=1, green=1/3, blue=0, alpha=0.75' "$script"; then
    echo "scripts/make_transparent_cards.py no longer documents red=1, green=0.5, blue=0.25 => red=1, green=1/3, blue=0, alpha=0.75" >&2
    return 1
  fi
  if ! grep -qF 'red=1, green=1, blue=1 => alpha=0, rgb=<anything>' "$script"; then
    echo "scripts/make_transparent_cards.py no longer documents red=1, green=1, blue=1 => alpha=0, rgb=<anything>" >&2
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

# Fresh copy of the converter inputs to tamper with.
stage() {
  rm -rf "$work/pkg"
  mkdir -p "$work/pkg/scripts" "$work/pkg/.github/workflows"
  cp "$repo/scripts/make_transparent_cards.py" "$work/pkg/scripts/make_transparent_cards.py"
  cp "$repo/.github/workflows/ci.yml" "$work/pkg/.github/workflows/ci.yml"
  cp "$repo/.github/workflows/release.yml" "$work/pkg/.github/workflows/release.yml"
}

# The real checkout must pass as-is.
check_converter "$repo"

# Tamper 1: the converter no longer documenting the worked example must fail
# (silent rewrite of the alpha math caught via its documented contract).
stage
rewrite 'green=0, blue=0, alpha=0.5' 'green=0.25, blue=0, alpha=0.75' \
  "$repo/scripts/make_transparent_cards.py" "$work/pkg/scripts/make_transparent_cards.py"
if check_converter "$work/pkg" 2>/dev/null; then
  echo "FAIL: documented worked example rewritten in scripts/make_transparent_cards.py not detected" >&2
  exit 1
fi

# Tamper 2: the converter's white-card example vanishing must fail.
stage
rewrite 'red=1, green=1, blue=1 => alpha=0, rgb=<anything>' 'red=1, green=1, blue=1 => rgb=<anything>' \
  "$repo/scripts/make_transparent_cards.py" "$work/pkg/scripts/make_transparent_cards.py"
if check_converter "$work/pkg" 2>/dev/null; then
  echo "FAIL: white-card example removed from scripts/make_transparent_cards.py not detected" >&2
  exit 1
fi

# Tamper 3: a workflow growing a direct run: step for the converter must fail
# (the guard is what keeps its output honest, so re-wiring it is a review-time
# call).
stage
rewrite '- run: bash scripts/test-make-transparent-cards.sh' \
  '- run: bash scripts/test-make-transparent-cards.sh
      - run: python3 scripts/make_transparent_cards.py' \
  "$repo/.github/workflows/ci.yml" "$work/pkg/.github/workflows/ci.yml"
if check_converter "$work/pkg" 2>/dev/null; then
  echo "FAIL: workflow run: step for scripts/make_transparent_cards.py not detected" >&2
  exit 1
fi

# (d) the pillow install feeding this guard in ci.yml must be runner-safe:
# GitHub's ubuntu-latest system Python is externally managed (PEP 668), so a
# bare `python3 -m pip install pillow` aborts with externally-managed-environment
# and the guard step below is silently skipped on the runner. Assert the pillow
# install step carries the documented --break-system-packages escape.
if ! grep -E '^[[:space:]]*- run:[[:space:]]*python3 -m pip install' "$repo/.github/workflows/ci.yml" | grep -qF -- '--break-system-packages'; then
  echo "FAIL: the pillow install step in .github/workflows/ci.yml does not pass --break-system-packages; on an externally-managed (PEP 668) runner the install aborts and this guard never runs" >&2
  exit 1
fi

# (e) the python contract test: white -> alpha 0, black unchanged, the worked
# example, asserted against the shipped converter's real webp output.
if ! python3 "$here/test-make-transparent-cards.py"; then
  echo "FAIL: python3 scripts/test-make-transparent-cards.py exited non-zero" >&2
  exit 1
fi

echo "PASS: card converter documented and out of CI run: steps, tamper cases caught, and python contract test green"
