#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
for pair in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  inkscape assets/icon.svg -w "${pair#*:}" --export-filename="android/app/src/main/res/mipmap-${pair%:*}/ic_launcher.png" >/dev/null
done
icons=ios/Runner/Assets.xcassets/AppIcon.appiconset
node -e 'for(const r of require("./ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json").images)console.log(r.filename,parseFloat(r.size)*parseInt(r.scale))' | sort -u | while read -r name size; do
  inkscape assets/icon.svg -w "$size" --export-filename="$icons/$name" >/dev/null
done
