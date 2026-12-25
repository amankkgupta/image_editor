#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")/.."

flutter build web --no-web-resources-cdn --base-href /app/ --output build/site/app
cp -R site/. build/site/
mkdir -p build/site_worker
dart compile js -O2 --no-source-maps -o build/site_worker/processing_worker.js tool/processing_worker.dart
cp build/site_worker/processing_worker.js build/site/app/processing_worker.js
rm -f build/site/app/processing_worker.js.deps
