#!/bin/bash
# Builds out/spot and signs it, always in the same way: so the Keychain knows it again. See sign.sh.
set -e
cd "$(dirname "$0")/.."; source env.sh; id=com.awesamarth.blood-music.spot
blood build librespot.spot.main -o out/spot
./sign.sh $id out/spot
codesign --verify --strict out/spot && codesign -d -r- out/spot 2>&1 | tail -1
