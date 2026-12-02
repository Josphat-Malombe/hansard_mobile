#!/usr/bin/env bash
set -euo pipefail

FLUTTER_VERSION="3.47.4"
FLUTTER_DIR="/tmp/flutter"

echo "Installing Flutter ${FLUTTER_VERSION}..."

git clone \
  --depth 1 \
  --branch "${FLUTTER_VERSION}" \
  https://github.com/flutter/flutter.git \
  "$FLUTTER_DIR"

export PATH="$FLUTTER_DIR/bin:$PATH"

flutter --version
flutter config --enable-web

echo "Installing project dependencies..."
flutter pub get

echo "Building Flutter web..."
flutter build web --release

echo "Flutter web build completed."