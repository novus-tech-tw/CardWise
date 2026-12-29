#!/bin/bash
# Build once and merge the strings the Swift compiler extracted into the String
# Catalogs, then report what still needs a translation. Run after adding or changing
# user-visible text. Usage: Scripts/sync_strings.sh [derived-data-dir]
set -euo pipefail
cd "$(dirname "$0")/.."

derived="${1:-build/strings}"
xcodegen generate --quiet
xcodebuild build -quiet -project CardWise.xcodeproj -scheme CardWise \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO

objects="$derived/Build/Intermediates.noindex/CardWise.build/Debug-iphonesimulator"
sync_target() {
  local target="$1"; shift
  local args=()
  while IFS= read -r file; do args+=(--stringsdata "$file"); done \
    < <(find "$objects/$target.build" -name '*.stringsdata')
  xcrun xcstringstool sync "$@" "${args[@]}"
}
sync_target CardWise CardWise/Resources/Localizable.xcstrings CardWise/Resources/AppShortcuts.xcstrings
sync_target CardWiseWidget CardWiseWidget/Localizable.xcstrings

python3 Scripts/localization.py check --stringsdata "$derived"
