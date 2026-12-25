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

rm -rf dist
mkdir -p dist/app

cp -R site/. dist/
cp -R build/web/. dist/app/