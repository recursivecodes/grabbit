#!/bin/bash
# Builds, signs, notarizes and publishes a Grabbit release.
#
#   scripts/release.sh                 # next patch version (v0.4.0 → 0.4.1)
#   VERSION=0.5.0 scripts/release.sh   # a specific version
#   DRY_RUN=1 scripts/release.sh       # everything up to (not including) upload, tag and push
#
# Settings come from release.local.env (not committed): see release.local.env.example.
set -euo pipefail
cd "$(dirname "$0")/.."

ENV_FILE=release.local.env
[ -f "$ENV_FILE" ] || { echo "Missing $ENV_FILE (copy release.local.env.example)."; exit 1; }
source "$ENV_FILE"
: "${AWS_PROFILE:?}" "${BUCKET:?Run make infra first}" "${PREFIX:?}" "${CF_DOMAIN:?}"
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY (your Developer ID Application certificate)}"
: "${NOTARY_PROFILE:=grabbit-notary}"
: "${AWS_REGION:=eu-west-1}"
export AWS_PROFILE AWS_REGION
DRY_RUN=${DRY_RUN:-0}
BRANCH=${RELEASE_BRANCH:-mine}

step() { printf '\n\033[1m▸ %s\033[0m\n' "$*"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$*"; exit 1; }

# ── Preflight ────────────────────────────────────────────────────────────────
step "Checking"
[ "$(git rev-parse --abbrev-ref HEAD)" = "$BRANCH" ] || die "Not on '$BRANCH'."
[ -z "$(git status --porcelain)" ] || die "Uncommitted changes; commit or stash them first."
security find-identity -v -p codesigning | grep -qF "$SIGN_IDENTITY" \
    || die "Signing certificate '$SIGN_IDENTITY' isn't in your keychain."
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
    || die "No notary credentials '$NOTARY_PROFILE'. Run: make notary-setup"
aws sts get-caller-identity >/dev/null 2>&1 || die "Not signed in to AWS. Run: aws sso login --profile $AWS_PROFILE"

step "Testing"
make test || die "Tests failed; not releasing."

# The last release on this branch (tags fetched from elsewhere don't count).
LAST_TAG=$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>/dev/null || true)
if [ -z "${VERSION:-}" ]; then
    NEXT=$(scripts/next_version.sh) || die "Nothing new to release since ${LAST_TAG:-the start}."
    VERSION=$(sed -n 1p <<<"$NEXT")
    REASON=$(sed -n 2p <<<"$NEXT")
else
    REASON="set by VERSION"
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must look like 1.2.3 (got '$VERSION')."
TAG="v$VERSION"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "Tag $TAG already exists."
BUILD_NUMBER=$(git rev-list --count HEAD)
BASE="https://${DOWNLOAD_DOMAIN:-$CF_DOMAIN}/$PREFIX"
echo "Releasing $VERSION ($REASON), build $BUILD_NUMBER"

# ── Build + sign ─────────────────────────────────────────────────────────────
step "Building (universal, signed with $SIGN_IDENTITY)"
UNIVERSAL=1 VERSION="$VERSION" BUILD_NUMBER="$BUILD_NUMBER" \
    UPDATE_URL="$BASE/latest.json" SIGN_IDENTITY="$SIGN_IDENTITY" bash build.sh
APP=build/Grabbit.app
codesign --verify --strict --deep "$APP"

# ── Notarize + staple ────────────────────────────────────────────────────────
mkdir -p dist
ZIP="dist/Grabbit-$VERSION.zip"
step "Notarizing (usually 1–3 minutes)"
ditto -c -k --keepParent "$APP" dist/notarize.zip
xcrun notarytool submit dist/notarize.zip --keychain-profile "$NOTARY_PROFILE" --wait
rm dist/notarize.zip
xcrun stapler staple "$APP"
spctl --assess --type execute "$APP" || die "Gatekeeper rejected the notarized app."
ditto -c -k --keepParent "$APP" "$ZIP"
SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)
SIZE=$(stat -f%z "$ZIP")
echo "$ZIP  $SIZE bytes  sha256 $SHA"

# ── Release notes + feed + page ──────────────────────────────────────────────
step "Writing release notes and download page"
RANGE=${LAST_TAG:+$LAST_TAG..}HEAD
git log "$RANGE" --no-merges --pretty=format:'%s' > dist/notes.txt || true
aws s3 cp "s3://$BUCKET/$PREFIX/releases.json" dist/releases.json --only-show-errors 2>/dev/null \
    || echo '[]' > dist/releases.json
python3 scripts/release_page.py --version "$VERSION" --zip "$(basename "$ZIP")" --sha "$SHA" \
    --size "$SIZE" --notes dist/notes.txt --releases dist/releases.json --base "$BASE" --out dist

if [ "$DRY_RUN" = 1 ]; then
    step "Dry run: stopping before upload, tag and push"
    echo "Built and notarized: $ZIP"
    echo "Page preview:        open dist/index.html"
    echo "Will be published at: $BASE/index.html"
    exit 0
fi

# ── Publish ──────────────────────────────────────────────────────────────────
step "Uploading to s3://$BUCKET/$PREFIX/"
aws s3 cp "$ZIP" "s3://$BUCKET/$PREFIX/$(basename "$ZIP")" --only-show-errors \
    --cache-control "public, max-age=31536000, immutable" --content-type application/zip
for f in releases.json latest.json; do
    aws s3 cp "dist/$f" "s3://$BUCKET/$PREFIX/$f" --only-show-errors \
        --cache-control "public, max-age=60" --content-type application/json
done
aws s3 cp dist/index.html "s3://$BUCKET/$PREFIX/index.html" --only-show-errors \
    --cache-control "public, max-age=60" --content-type "text/html; charset=utf-8"

# ── Tag + push (to the fork only) ────────────────────────────────────────────
step "Tagging $TAG and pushing to origin"
git tag -a "$TAG" -m "Grabbit $VERSION"
git push origin "$BRANCH" "$TAG"

step "Released Grabbit $VERSION"
echo "Running copies will offer the update within 6 hours (or at next launch)."
echo
echo "  Download page:"
echo "  $BASE/index.html"
echo
