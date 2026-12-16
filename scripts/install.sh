#!/bin/bash
# Compila, instala OptiReader en /Applications y deja una sola entrada en «Abrir con».
set -euo pipefail
cd "$(dirname "$0")/.."
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
STAGE_DIR="$STAGE" ./scripts/bundle.sh
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
pkill -x OptiReader 2>/dev/null || true
rm -rf /Applications/OptiReader.app
ditto "$STAGE/OptiReader.app" /Applications/OptiReader.app
"$LSR" -u "$PWD/build.nosync/OptiReader.app" >/dev/null 2>&1 || true
"$LSR" -f /Applications/OptiReader.app
echo "OK: /Applications/OptiReader.app"
