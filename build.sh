#!/bin/sh
# Builds dist/Tern.app and puts a copy in ~/Applications. Needs only Apple's command line tools (xcode-select --install).
set -eu
cd "$(dirname "$0")"

# ./build.sh --universal makes an app for both Apple silicon and Intel; without it, only for this Mac.
bin=".build/Tern"
if [ "${1:-}" = "--universal" ]; then
  swift build -c release --triple arm64-apple-macosx14.0 --scratch-path .build/arm & arm=$!
  swift build -c release --triple x86_64-apple-macosx14.0 --scratch-path .build/x86 & x86=$!
  wait $arm; wait $x86
  lipo -create .build/arm/release/Tern .build/x86/release/Tern -output "$bin"
else
  swift build -c release
  cp "$(swift build -c release --show-bin-path)/Tern" "$bin"
fi
# The compiler notes where the source lay, home folder and all. Nobody else needs to know that.
strip -S -x "$bin"

app="dist/Tern.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/Tern.iconset
cp Info.plist "$app/Contents/Info.plist"
cp "$bin" "$app/Contents/MacOS/Tern"
rm -rf "$app/Contents/Resources/Wallpapers"
cp -R Resources/Wallpapers "$app/Contents/Resources/Wallpapers"

"$bin" --make-icon .build/Tern.iconset
iconutil -c icns .build/Tern.iconset -o "$app/Contents/Resources/Tern.icns"

# Signed with Tern's certificate if this Mac has it, otherwise for this Mac only.
./signing.sh sign "$app"
codesign --verify --strict "$app"
echo "Built $app"

# Copied beside the old one first, so a failed copy never leaves a broken app there.
apps="$HOME/Applications"
new="$apps/.Tern.new.app"
mkdir -p "$apps"
rm -rf "$new"
ditto "$app" "$new"
codesign --verify --strict "$new"
rm -rf "$apps/Tern.app"
mv "$new" "$apps/Tern.app"
echo "Installed ~/Applications/Tern.app (quit and reopen Tern if it is running)"
