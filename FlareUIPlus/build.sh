#!/usr/bin/env bash
# Builds dist/FlareUIPlus.zip: the addon folder, without tests, git or old builds.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf dist
mkdir -p dist/FlareUIPlus
tar --exclude=./.git --exclude=./dist --exclude=./tests --exclude=./build.sh -cf - . | tar -xf - -C dist/FlareUIPlus
( cd dist && zip -qr FlareUIPlus.zip FlareUIPlus )
echo "Built dist/FlareUIPlus.zip"
