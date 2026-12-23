#!/bin/sh
# Builds Astro.app into build/. Needs a Mac with Xcode or its command line tools.
set -eu
cd "$(dirname "$0")/.."
# ASTRO_UNIVERSAL=1 builds for Apple and Intel Macs. That needs Xcode, not only its tools.
set -- -c release
[ -z "${ASTRO_UNIVERSAL:-}" ] || set -- "$@" --arch arm64 --arch x86_64
app="build/Astro.app"
# ASTRO_PRACTICE=1 makes the practice build, which only works in its own window. Never give it to anyone.
if [ -n "${ASTRO_PRACTICE:-}" ]; then
  set -- "$@" -Xswiftc -DPRACTICE --scratch-path .build/practice
  app="build/Astro Practice.app"
fi
swift build "$@" --product Astro
bin="$(swift build "$@" --show-bin-path)"
rm -rf "$app" build/AppIcon.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
cp "$bin/Astro" "$app/Contents/MacOS/Astro"
# Leaves out debug notes, which hold folder names of the Mac that built it.
strip -S -x "$app/Contents/MacOS/Astro"
cp Assets/Logo.png "$app/Contents/Resources/Logo.png"
cp Assets/Info.plist "$app/Contents/Info.plist"
[ -z "${ASTRO_PRACTICE:-}" ] || plutil -replace CFBundleIdentifier -string app.astro.practice "$app/Contents/Info.plist"
for size in 16 32 128 256 512; do
  sips -z $size $size Assets/AppIcon.png --out "build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double Assets/AppIcon.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset
# "-" signs for this Mac only. Set ASTRO_SIGN_AS to use your own certificate,
# which also keeps macOS permissions when you build again.
codesign --force --sign "${ASTRO_SIGN_AS:--}" "$app"
echo "Built $app"
