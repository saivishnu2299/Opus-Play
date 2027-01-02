#!/bin/bash
# Builds "out/Opus Play.app": the program, its fonts, its icon, and a signature that stays the same from build to build.
set -e
cd "$(dirname "$0")/../.."; source env.sh
if [ "$1" = swap ]; then
  [ -d "out/Opus Play-next.app" ] || { echo "nothing waits to be put in place"; exit 1; }
  if pgrep -x Bloodify > /dev/null; then echo "Opus Play is still running"; exit 1; fi
  rm -rf "out/Opus Play.app"; mv "out/Opus Play-next.app" "out/Opus Play.app"; echo "out/Opus Play.app is the new one"; exit
fi
# Only what is seen says Opus Play. The identifier, the folders, the Keychain and the program inside keep their name:
# by those macOS and the app find the sign-in, the settings and what was allowed.
id=com.awesamarth.bloodify; version=0.3.0; new="out/.Opus Play.app"; app="out/Opus Play.app"; tmp=$(mktemp -d); trap 'rm -rf "$tmp" "$new"' EXIT
rm -rf "$new"; mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources/fonts"
# Optimized as a whole: a tenth less work while scrolling than module by module, and half a megabyte smaller.
blood build --release --opt 2 --lto full bloodify.main -o "$new/Contents/MacOS/Bloodify"
cp app/bloodify/fonts/*.ttf app/bloodify/fonts/*.txt "$new/Contents/Resources/fonts/"

# Every licence of what is built in, in one file; the About window says in short what this is.
{ cat NOTICE; for f in LICENSE librespot/NOTICE vorbis/NOTICE app/bloodify/NOTICE app/bloodify/fonts/*-OFL.txt licenses/*; do printf '\n\n======== %s ========\n\n' "$f"; cat "$f"; done; } > "$new/Contents/Resources/NOTICES.txt"
cp app/bloodify/mac/Credits.rtf "$new/Contents/Resources/"
mkdir -p "$new/Contents/Resources/Video"
cp app/bloodify/video/{match.js,player.js,player.html} app/bloodify/opus/film.js "$new/Contents/Resources/Video/"

# The icon is drawn once and kept; delete a file to draw it again. icon.car holds the dark, clear and tinted ones
# of macOS 26 and later, and only drawing that one needs Xcode.
icon=app/bloodify/opus/icon
if [ ! -f $icon.icns ]; then
  swiftc $icon.swift -o "$tmp/draw"; mkdir "$tmp/i.iconset"
  for s in 16 32 128 256 512; do
    "$tmp/draw" "$tmp/i.iconset/icon_${s}x$s.png" $s
    "$tmp/draw" "$tmp/i.iconset/icon_${s}x$s@2x.png" $((s * 2))
  done
  iconutil -c icns "$tmp/i.iconset" -o $icon.icns
fi
if [ ! -f $icon.car ]; then
  mkdir "$tmp/car"
  xcrun actool "$PWD/$icon.icon" --compile "$tmp/car" --app-icon icon --platform macosx --minimum-deployment-target 15.0 \
    --output-partial-info-plist "$tmp/car.plist" --output-format human-readable-text --errors > /dev/null
  cp "$tmp/car/Assets.car" $icon.car
fi
cp $icon.icns "$new/Contents/Resources/Bloodify.icns"; cp $icon.car "$new/Contents/Resources/Assets.car"

cat > "$new/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$id</string>
  <key>CFBundleName</key><string>Opus Play</string>
  <key>CFBundleDisplayName</key><string>Opus Play</string>
  <key>CFBundleExecutable</key><string>Bloodify</string>
  <key>CFBundleIconFile</key><string>Bloodify</string>
  <key>CFBundleIconName</key><string>icon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <!-- macOS keeps memory that was given back unless it is told not to: 128 MB while a song plays, 80 with this. -->
  <key>LSEnvironment</key><dict><key>MallocSpaceEfficient</key><string>1</string></dict>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAudioCaptureUsageDescription</key><string>Opus Play plays the sound of Spotify's own player through its equalizer and visualizers. Nothing is recorded or saved.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSHumanReadableCopyright</key><string>© 2026 Awesamarth. MIT License.</string>
</dict></plist>
P

# So that the Keychain knows every build for the same app.
./sign.sh $id "$new"
[ -f out/music ] && ./sign.sh com.awesamarth.blood-music out/music
codesign --verify --strict "$new"
# A running app is not pulled away from under itself: the new one waits beside it, and the next run of this puts it in place.
if pgrep -x Bloodify > /dev/null; then
  rm -rf "out/Opus Play-next.app"; mv "$new" "out/Opus Play-next.app"
  echo "Opus Play is running: the new one is out/Opus Play-next.app. Close Opus Play and run: $0 swap"; exit
fi
rm -rf "$app" "out/Opus Play-next.app"; mv "$new" "$app"
echo "$app  $(du -sh "$app" | cut -f1)"
