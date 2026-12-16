#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
sh ./scripts/build_app.sh
rm -rf /Applications/gCosmos.app
cp -R dist/gCosmos.app /Applications/gCosmos.app
echo "Installed /Applications/gCosmos.app"
