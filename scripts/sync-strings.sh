#!/usr/bin/env bash
# Builds the app and merges every localizable string into the String Catalogs. Xcode syncs a target's own catalog on
# build, but not the packages' strings, which are looked up in the app's catalog (String(localized:) uses Bundle.main).
set -euo pipefail
cd "$(dirname "$0")/.."

derived="$(mktemp -d)"
trap 'rm -rf "$derived"' EXIT
xcodegen generate --quiet
xcodebuild build -quiet -scheme EarReader -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO

products="$derived/Build/Intermediates.noindex"
# Package targets build into <Name>.build/…/<Name>-t.build; the app and widget into EarReader.build/…/<Target>.build.
IFS=$'\n' # one path per line
app=($(find "$products/EarReader.build" -path '*/EarReader.build/Objects-normal/*' -name '*.stringsdata'
  find "$products"/{Library,Playback,MediaParsing}.build -name '*.stringsdata'))
widgets=($(find "$products/EarReader.build" -path '*/EarReaderWidgets.build/*' -name '*.stringsdata'))
unset IFS

xcrun xcstringstool sync App/Resources/Localizable.xcstrings --stringsdata "${app[@]}"
xcrun xcstringstool sync Widgets/Localizable.xcstrings --stringsdata "${widgets[@]}"
echo "Synced ${#app[@]} app and ${#widgets[@]} widget source files."
