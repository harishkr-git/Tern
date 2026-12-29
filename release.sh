#!/bin/bash
# Makes what goes on the Releases page, in dist/release: Tern.dmg, Tern.app.zip and their checksums.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh --universal
# Tern only installs updates signed like itself.
codesign -d -r- dist/Tern.app 2>&1 | grep -q "certificate leaf" || { echo "Stopped: this Mac doesn't have Tern's signing certificate (./signing.sh restore <file>)."; exit 1; }
out="dist/release"; stage=".build/dmg"
rm -rf "$out" "$stage"; mkdir -p "$out" "$stage"
ditto --norsrc --noextattr dist/Tern.app "$stage/Tern.app"
xattr -cr "$stage/Tern.app"
codesign --verify --strict "$stage/Tern.app"
ditto -c -k --norsrc --noextattr --keepParent "$stage/Tern.app" "$out/Tern.app.zip"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname Tern -srcfolder "$stage" -format UDZO -ov "$out/Tern.dmg"

# Nothing about the Mac it was built on may be inside.
for word in "$(id -un)" "$HOME" "$(scutil --get LocalHostName)" "$(scutil --get ComputerName)" "$(hostname -s)"; do
  if grep -rqaiF -- "$word" "$stage/Tern.app"; then echo "Stopped: the app has a personal detail of this Mac in it."; rm -rf "$out"; exit 1; fi
done
(cd "$out" && shasum -a 256 Tern.dmg Tern.app.zip > SHA256.txt && cat SHA256.txt)
