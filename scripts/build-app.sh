#!/bin/bash
set -euo pipefail

# Build Wordsmith.app bundle from SPM executable
# Usage: ./scripts/build-app.sh [--release] [--bundle-model]

APP_NAME="Wordsmith"
BUILD_DIR=".build"
OUTPUT_DIR="build"
MODEL_ID="Irfanuruchi/SmolLM2-1.7B-Instruct-MLX-4bit"
MODEL_CACHE_DIR="$HOME/Library/Caches/models/$MODEL_ID"
MODEL_FILES=(config.json model.safetensors model.safetensors.index.json tokenizer.json tokenizer_config.json generation_config.json chat_template.jinja)

# Parse args
CONFIG="debug"
SWIFT_FLAGS=""
BUNDLE_MODEL=false

for arg in "$@"; do
    case "$arg" in
        --release) CONFIG="release"; SWIFT_FLAGS="-c release" ;;
        --bundle-model) BUNDLE_MODEL=true ;;
    esac
done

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

# Bundle model if requested
if [[ "$BUNDLE_MODEL" == true ]]; then
    MODEL_DIR="$RESOURCES/Models"
    mkdir -p "$MODEL_DIR"

    # Try local cache first, then download via huggingface-cli
    if [[ -d "$MODEL_CACHE_DIR" ]]; then
        echo "Copying model from local cache..."
        SOURCE_DIR="$MODEL_CACHE_DIR"
    else
        echo "Downloading model from HuggingFace..."
        DOWNLOAD_DIR="$OUTPUT_DIR/model-download"
        mkdir -p "$DOWNLOAD_DIR"

        for file in "${MODEL_FILES[@]}"; do
            curl -L --progress-bar \
                "https://huggingface.co/$MODEL_ID/resolve/main/$file" \
                -o "$DOWNLOAD_DIR/$file"
        done
        SOURCE_DIR="$DOWNLOAD_DIR"
    fi

    for file in "${MODEL_FILES[@]}"; do
        if [[ -f "$SOURCE_DIR/$file" ]]; then
            cp "$SOURCE_DIR/$file" "$MODEL_DIR/$file"
        fi
    done

    MODEL_SIZE=$(du -sh "$MODEL_DIR" | cut -f1)
    echo "Bundled model ($MODEL_SIZE)"
fi

echo ""
echo "Built $APP_BUNDLE (v$VERSION, $CONFIG)"
echo ""
echo "To install:  cp -r $APP_BUNDLE /Applications/"
echo "To run:      open $APP_BUNDLE"
