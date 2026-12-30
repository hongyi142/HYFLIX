#!/usr/bin/env bash
# Builds hyflix.netlify.app: the app at /, the download page at /download. Netlify runs this on every push.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v flutter >/dev/null; then
  git clone --quiet --depth 1 --branch 3.41.7 https://github.com/flutter/flutter.git "$HOME/flutter"
  export PATH="$HOME/flutter/bin:$PATH"
fi
flutter build web --release --no-web-resources-cdn
node tool/heal.mjs
rm -rf build/web/download
cp -r site build/web/download
