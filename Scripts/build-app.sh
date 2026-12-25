#!/bin/zsh
# Builds COSMOS.app: sandboxed, hardened runtime, ad-hoc signed for this Mac.
# Output goes outside the project because iCloud adds metadata to synced folders, which invalidates the signature.
set -euo pipefail
cd "${0:A:h}/.."
output="${COSMOS_BUILD_DIR:-$HOME/Library/Developer/CosmosBuild}"

swift build -c release --product Cosmos --scratch-path "$output/app"

app="$output/COSMOS.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$output/app/release/Cosmos" "$app/Contents/MacOS/Cosmos"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R Resources/Landscapes Resources/Artwork Resources/Shaders Resources/Ephemeris Resources/Licences Resources/Stars \
  Resources/EarthOrientation Resources/Constellations Resources/DeepSky Resources/Maps Resources/Survey Resources/Science Resources/Space "$app/Contents/Resources/"
xattr -cr "$app"
codesign --force --sign - --options runtime --entitlements Resources/Cosmos.entitlements "$app"
codesign --verify --strict "$app"

# The signed entitlements must be exactly the approved list.
granted=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o - - \
  | /usr/bin/python3 -I -c 'import json,sys; print("\n".join(sorted(json.load(sys.stdin))))')
approved=$(sed -n 's/.*"\(.*\)", \/\/ approved.*/\1/p' Sources/CosmosSecurity/EntitlementPolicy.swift | sort)
if [[ "$granted" != "$approved" ]]; then
  print -u2 "Entitlements differ from EntitlementPolicy.approved.\nSigned:\n$granted\nApproved:\n$approved"
  exit 1
fi
print "Built $app"
