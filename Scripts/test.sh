#!/bin/zsh
# Runs the tests. Extra arguments go to `swift test`, for example: Scripts/test.sh --filter CosmosCoreTests
set -euo pipefail
cd "${0:A:h}/.."
output="${COSMOS_BUILD_DIR:-$HOME/Library/Developer/CosmosBuild}"

flags=()
tools=$(xcode-select -p)
if [[ "$tools" == */CommandLineTools ]]; then
  # The Command Line Tools ship Swift Testing outside the default search path.
  frameworks="$tools/Library/Developer/Frameworks"
  flags=(--disable-xctest -Xswiftc -F -Xswiftc "$frameworks" -Xlinker -F -Xlinker "$frameworks"
         -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$tools/Library/Developer/usr/lib")
fi
# Tests that were not compiled again after a type changed can crash or read wrong values. So when the sources are newer than the last run,
# every test file counts as changed.
stamp="$output/test/cosmos-tests-stamp"
if [[ ! -e "$stamp" || -n "$(find Sources Package.swift -type f -newer "$stamp" -print -quit)" ]]; then
  find Tests -name '*.swift' -exec touch {} +
fi
mkdir -p "$output/test"
touch "$stamp"
swift test --scratch-path "$output/test" $flags "$@"
