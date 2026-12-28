#!/bin/bash
set -e

# Install Flutter if unavailable
if ! command -v flutter >/dev/null 2>&1; then
    git clone --depth 1 --branch stable \
        https://github.com/flutter/flutter.git /tmp/flutter

    export PATH="/tmp/flutter/bin:$PATH"
fi

flutter pub get
flutter build web --release --base-href /app/
mkdir -p build/site_worker
dart compile js -O2 --no-source-maps \
    -o build/site_worker/processing_worker.js tool/processing_worker.dart

rm -rf dist
mkdir -p dist/app

cp -R site/. dist/
cp -R build/web/. dist/app/
cp build/site_worker/processing_worker.js dist/app/
