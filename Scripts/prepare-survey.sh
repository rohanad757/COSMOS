#!/bin/zsh
# Usage: Scripts/prepare-survey.sh <folder with Npix0.jpg ... Npix767.jpg of order 3>. See Resources/Survey/SOURCE.md.
set -euo pipefail
folder="${1:A}"
cd "${0:A:h}/.."
tool=$(mktemp -d)
swiftc -O -o "$tool/prepare" Sources/CosmosRendering/SkyTile.swift Scripts/prepare-survey/main.swift
"$tool/prepare" "$folder" Resources/Survey/dss2.tiles
