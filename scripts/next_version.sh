#!/bin/bash
# Prints the next release version, worked out from the commits since the last
# release tag on this branch (Conventional Commits style subjects):
#
#   feat!: … / fix!: … or "BREAKING CHANGE" in a body   → major   0.4.3 → 1.0.0
#   any feat: …                                         → minor   0.4.3 → 0.5.0
#   anything else (fix:, tweak:, chore:, build: …)      → patch   0.4.3 → 0.4.4
#
# Output: the version on line 1, the reason on line 2. Exits 1 if there's
# nothing new to release.
set -euo pipefail
cd "$(dirname "$0")/.."

# Only tags in this branch's history count, so tags fetched from other remotes
# (e.g. upstream's releases) can't hijack the numbering.
LAST_TAG=$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>/dev/null || true)
RANGE=${LAST_TAG:+$LAST_TAG..}HEAD

SUBJECTS=$(git log "$RANGE" --no-merges --format=%s)
[ -n "$SUBJECTS" ] || { echo "Nothing to release: no commits since ${LAST_TAG:-the start}." >&2; exit 1; }

count() { { grep -Ec "$1" <<<"$SUBJECTS" || true; }; }
TOTAL=$(wc -l <<<"$SUBJECTS" | tr -d ' ')
FEATS=$(count '^feat(\([^)]*\))?!?:')
FIXES=$(count '^fix(\([^)]*\))?!?:')
OTHER=$((TOTAL - FEATS - FIXES))
BREAKING=$(count '^[a-z]+(\([^)]*\))?!:')
if git log "$RANGE" --no-merges --format=%b | grep -q 'BREAKING CHANGE'; then BREAKING=$((BREAKING + 1)); fi

IFS=. read -r MA MI PA <<<"${LAST_TAG#v}"
MA=${MA:-0}; MI=${MI:-0}; PA=${PA:-0}
if   [ "$BREAKING" -gt 0 ]; then BUMP=major; VERSION="$((MA + 1)).0.0"
elif [ "$FEATS" -gt 0 ];    then BUMP=minor; VERSION="$MA.$((MI + 1)).0"
else                             BUMP=patch; VERSION="$MA.$MI.$((PA + 1))"
fi

plural() { [ "$1" = 1 ] && echo "$1 $2" || echo "$1 $3"; }
PARTS=()
[ "$BREAKING" -gt 0 ] && PARTS+=("$(plural "$BREAKING" "breaking change" "breaking changes")")
[ "$FEATS" -gt 0 ]    && PARTS+=("$(plural "$FEATS" "new feature" "new features")")
[ "$FIXES" -gt 0 ]    && PARTS+=("$(plural "$FIXES" "fix" "fixes")")
[ "$OTHER" -gt 0 ]    && PARTS+=("$(plural "$OTHER" "other change" "other changes")")
SUMMARY=$(IFS=,; echo "${PARTS[*]}" | sed 's/,/, /g')

echo "$VERSION"
echo "$BUMP: $SUMMARY since ${LAST_TAG:-the start}"
