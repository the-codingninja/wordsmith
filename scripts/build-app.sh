#!/bin/bash
set -euo pipefail

# Build Wordsmith.app bundle from SPM executable
# Usage: ./scripts/build-app.sh [--release]

APP_NAME="Wordsmith"
BUNDLE_ID="com.wordsmith.app"
BUILD_DIR=".build"
OUTPUT_DIR="build"

# Parse args
CONFIG="debug"
SWIFT_FLAGS=""
if [[ "${1:-}" == "--release" ]]; then
    CONFIG="release"
    SWIFT_FLAGS="-c release"
fi

echo "Building $APP_NAME ($CONFIG)..."

# Build the executable
swift build $SWIFT_FLAGS

# Locate the binary
BINARY="$BUILD_DIR/$CONFIG/$APP_NAME"
if [[ ! -f "$BINARY" ]]; then
    echo "Error: Binary not found at $BINARY"
    exit 1
fi

# Read version from Info.plist
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist 2>/dev/null || echo "0.1.0")

# Set up .app bundle structure
APP_BUNDLE="$OUTPUT_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

# Copy binary
cp "$BINARY" "$MACOS/$APP_NAME"

# Copy Info.plist and set executable name
cp Info.plist "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string $APP_NAME" "$CONTENTS/Info.plist" 2>/dev/null || \
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $APP_NAME" "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundlePackageType string APPL" "$CONTENTS/Info.plist" 2>/dev/null || \
/usr/libexec/PlistBuddy -c "Set :CFBundlePackageType APPL" "$CONTENTS/Info.plist"

echo "Built $APP_BUNDLE (v$VERSION, $CONFIG)"
echo ""
echo "To install:  cp -r $APP_BUNDLE /Applications/"
echo "To run:      open $APP_BUNDLE"
