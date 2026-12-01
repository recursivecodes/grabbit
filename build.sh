#!/bin/bash
set -e

APP="Grabbit"
BUILD="build"
BUNDLE="$BUILD/$APP.app"
MACOS="$BUNDLE/Contents/MacOS"

rm -rf "$BUNDLE"
mkdir -p "$MACOS" "$BUNDLE/Contents/Resources"

echo "Compiling..."
# UNIVERSAL=1 builds for both Apple Silicon and Intel (for releases);
# otherwise just for this Mac, which is quicker.
compile() {  # $1 = arch, $2 = output
    swiftc Sources/*.swift \
        -o "$2" \
        -framework AppKit \
        -framework Carbon \
        -framework CoreGraphics \
        -framework ScreenCaptureKit \
        -framework UserNotifications \
        -sdk "$(xcrun --show-sdk-path --sdk macosx)" \
        -target "$1-apple-macos13.0" \
        -suppress-warnings \
        -O
}
if [ "${UNIVERSAL:-0}" = "1" ]; then
    compile arm64  "$BUILD/$APP-arm64"
    compile x86_64 "$BUILD/$APP-x86_64"
    lipo -create "$BUILD/$APP-arm64" "$BUILD/$APP-x86_64" -output "$MACOS/$APP"
    rm "$BUILD/$APP-arm64" "$BUILD/$APP-x86_64"
else
    compile "$(uname -m)" "$MACOS/$APP"
fi

cp Resources/Info.plist "$BUNDLE/Contents/"
# Release builds stamp in the version and the update feed URL.
PLIST="$BUNDLE/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
fi
if [ -n "${BUILD_NUMBER:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"
fi
if [ -n "${UPDATE_URL:-}" ]; then
    /usr/libexec/PlistBuddy -c "Add :GrabbitUpdateURL string $UPDATE_URL" "$PLIST"
fi

echo "Generating icon..."
swift make_icon.swift "build/AppIcon.iconset"
iconutil -c icns "build/AppIcon.iconset" -o "$BUNDLE/Contents/Resources/AppIcon.icns"

echo "Signing..."
# SIGN_IDENTITY picks the certificate, e.g. "Developer ID Application" for
# releases (signed with the hardened runtime and a secure timestamp, as
# notarization requires). Without it, a local "Grabbit Dev" certificate is
# used if there is one: it gives TCC a stable identity so Screen Recording
# permission persists across rebuilds. Create it once in Keychain Access →
# Certificate Assistant → Create a Certificate (Name: "Grabbit Dev",
# Type: Code Signing, Self Signed Root). Otherwise the app is ad-hoc signed.
if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$BUNDLE"
    echo "Signed with '$SIGN_IDENTITY' (hardened runtime)"
elif security find-certificate -c "Grabbit Dev" ~/Library/Keychains/login.keychain-db &>/dev/null; then
    codesign --force --sign "Grabbit Dev" "$BUNDLE"
    echo "Signed with 'Grabbit Dev' certificate"
else
    codesign --force --sign - "$BUNDLE"
    echo "Warning: 'Grabbit Dev' certificate not found, used ad-hoc signing."
    echo "         TCC will not persist screen-recording permission across rebuilds."
    echo "         See build.sh for instructions to create the certificate."
fi

echo "Done: $BUNDLE"
echo ""
echo "Run with:  open $BUNDLE"
echo "  or:      open build/Grabbit.app"
