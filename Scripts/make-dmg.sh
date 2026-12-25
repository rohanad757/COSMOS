#!/bin/zsh
# Builds COSMOS and packs it into a disk image: open it and drag COSMOS to Applications.
# Usage: Scripts/make-dmg.sh [folder for the image, ~/Downloads by default]
set -euo pipefail
cd "${0:A:h}/.."
target="${1:-$HOME/Downloads}"
build="${COSMOS_BUILD_DIR:-$HOME/Library/Developer/CosmosBuild}"
Scripts/build-app.sh
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
image="$target/COSMOS-$version.dmg"
if [[ -e "$image" ]]; then
  print -u2 "$image already exists. Move it away first."
  exit 1
fi
contents=$(mktemp -d)
trap 'rm -rf "$contents"' EXIT
ditto "$build/COSMOS.app" "$contents/COSMOS.app"
ln -s /Applications "$contents/Applications"
cp Resources/AppIcon.icns "$contents/.VolumeIcon.icns"
hdiutil create -volname "COSMOS $version" -srcfolder "$contents" -format ULFO -quiet "$image"
hdiutil verify -quiet "$image"
print "Made $image"
