#!/usr/bin/env bash
set -euo pipefail

FLUTTER_VERSION="3.47.4"
FLUTTER_DIR="/tmp/flutter"

echo "Installing Flutter ${FLUTTER_VERSION}..."

git clone --depth 1 \
  --branch "${FLUTTER_VERSION}" \
  https://github.com/flutter/flutter.git \
  "$FLUTTER_DIR"

export PATH="$FLUTTER_DIR/bin:$PATH"

flutter --version
flutter config --enable-web

echo "Installing dependencies..."
flutter pub get

if [ -z "${API_BASE_URL:-}" ]; then
  echo "ERROR: API_BASE_URL is not configured."
  exit 1
fi

echo "Building production web application..."

flutter build web --release \
  --dart-define=API_BASE_URL="$API_BASE_URL"

echo "Build completed successfully."