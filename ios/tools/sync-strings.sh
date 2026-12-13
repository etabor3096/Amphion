#!/bin/zsh
# Fills App/Localizable.xcstrings with every user-facing string the app's Swift code marks for localization: SwiftUI
# text literals (Text("…"), Button("…"), …) and String(localized: "…") in models and services. xcodebuild does not
# update the catalog by itself; this builds with SWIFT_EMIT_LOC_STRINGS=YES, then syncs the catalog from the
# .stringsdata files the compiler wrote. Run from anywhere; pass a derived data folder to reuse one (default
# /tmp/amphion-strings).
set -euo pipefail
cd "${0:A:h}/.."
derived="${1:-/tmp/amphion-strings}"
xcodebuild -scheme Amphion -destination 'generic/platform=iOS Simulator' -derivedDataPath "$derived" \
  SWIFT_EMIT_LOC_STRINGS=YES build -quiet
args=()
for f in $(find "$derived/Build/Intermediates.noindex/Amphion.build/Debug-iphonesimulator/Amphion.build" \
  -name '*.stringsdata'); do
  args+=(--stringsdata "$f")
done
xcrun xcstringstool sync App/Localizable.xcstrings "${args[@]}"
echo "App/Localizable.xcstrings: $(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["strings"]))' App/Localizable.xcstrings) keys"
