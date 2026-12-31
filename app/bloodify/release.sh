#!/bin/bash
# Packs "out/Opus Play.app", as build.sh left it, for others: a zip and a disk image that keep the signature, and checksums.
#   app/bloodify/release.sh [APP]
set -e
cd "$(dirname "$0")/../.."; app=${1:-out/Opus Play.app}
codesign --verify --strict --deep "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
[ -s "$app/Contents/Resources/NOTICES.txt" ] || { echo "the licences are missing: build it again"; exit 1; }
if strings - "$app/Contents/MacOS/Bloodify" | grep -q "$HOME"; then echo "it names a folder of this Mac"; exit 1; fi
if otool -L "$app/Contents/MacOS/Bloodify" | tail -n +2 | grep -v "^	/System/\|^	/usr/lib/"; then echo "it needs libraries that others don't have"; exit 1; fi
dir=out/release; name=Opus-Play-$version-arm64.zip; mkdir -p $dir; rm -f "$dir/$name" "$dir/$name.sha256"
# Without this Mac's marks on the files; under the name it is meant to have.
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
ditto --norsrc --noextattr --noqtn "$app" "$tmp/Opus Play.app"
# A certificate for development holds its owner's name and is of no use elsewhere.
./sign.sh com.awesamarth.bloodify "$tmp/Opus Play.app" plain
ditto -c -k --norsrc --keepParent "$tmp/Opus Play.app" "$dir/$name"
(cd $dir && shasum -a 256 "$name" > "$name.sha256")
# As it will be unpacked elsewhere.
ditto -x -k "$dir/$name" "$tmp/x"; codesign --verify --strict --deep "$tmp/x/Opus Play.app"
ls -l "$dir/$name" | awk '{print $9, $5, "bytes"}'; cat "$dir/$name.sha256"

# The same app beside a way into the Applications folder.
image=${name%.zip}.dmg; mkdir "$tmp/image"; mv "$tmp/x/Opus Play.app" "$tmp/image/"; ln -s /Applications "$tmp/image/Applications"
rm -f "$dir/$image" "$dir/$image.sha256"
hdiutil create -quiet -volname "Opus Play" -srcfolder "$tmp/image" -fs HFS+ -format ULFO "$dir/$image"
hdiutil verify -quiet "$dir/$image"
(cd $dir && shasum -a 256 "$image" > "$image.sha256")
ls -l "$dir/$image" | awk '{print $9, $5, "bytes"}'; cat "$dir/$image.sha256"
