# Contributing

## Setup

```sh
./scripts/bootstrap.sh   # brew bundle + xcodegen generate
open EarReader.xcodeproj
```

Use the Xcode version in `.xcode-version`. CI runs on it, and other versions print a warning.

## Project file

`EarReader.xcodeproj` is generated from `project.yml` and git-ignored. Run `xcodegen generate` again after you:
- add, move or delete files under `App/` or `AppTests/`
- edit `project.yml` (targets, settings, Info.plist keys, entitlements)
- pull changes that did either of the above

`App/Resources/Info.plist` and `EarReader.entitlements` are also generated. Edit `project.yml` instead.

## Tests

```sh
# Packages: pure Swift, no simulator needed
for p in Packages/*/; do swift test --package-path "$p"; done

# App (same destination as CI)
xcodebuild test -scheme EarReader \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' \
  CODE_SIGNING_ALLOWED=NO
```

New tests use Swift Testing (`@Test`, `#expect`). UI tests (`UITests/`) use XCTest, as XCUITest requires.

### Demo library

Launching with `-UITestSeedLibrary` (Debug builds) replaces the library with ten public-domain classics in an in-memory store, played by a fake engine. UI tests, snapshot tests and App Store screenshots all use it (`App/Debug/DemoLibrary.swift`). Add it to the scheme's arguments to try it in the simulator.

### Snapshots

`AppTests/SnapshotTests.swift` renders key screens light and dark, at AX3 and with Increase Contrast. Rendering differs between Xcode versions, so references are recorded on CI only, and the suite is skipped unless `SNAPSHOT_TESTS` is set:

- A new snapshot: the PR's CI run records it and fails. Download the `snapshots` artifact, copy it into `AppTests/__Snapshots__` and commit.
- A deliberate UI change: Actions → **CI** → Run workflow with **record** ticked, then commit the artifact the same way.
- A failure: the `snapshots` artifact also holds the failing images.

### Fixtures

`Tests/Fixtures` holds small audio files for parser and import tests, and they are committed. `scripts/make-fixtures.sh` builds them with ffmpeg and Python 3. It deletes the folder and writes it again with the same bytes each time. To add or change a fixture, edit its recipe in the script and rerun it. Don't edit the files by hand. The script fails if the total goes over 2 MB.

## Strings

User-facing text lives in String Catalogs: `App/Resources/Localizable.xcstrings`, plus `Widgets/Localizable.xcstrings` for the widget. English only for now.

- SwiftUI literals (`Text("…")`, `Button("…")`) are localized already. Text that passes through a `String` needs `String(localized: "…")`, packages included. Package strings are looked up in the app's catalog.
- Counts are one key with plural variations in the catalog (`"\(count) Books"`), never `count == 1 ? "Book" : "Books"`.
- After adding or changing strings, run `scripts/sync-strings.sh` and commit the catalogs. It builds the app and merges the packages' strings, which Xcode's own sync misses.
- To spot hard-coded text, run with `-NSAccentuateLocalizedStrings YES`: localized text shows accents, hard-coded text doesn't.

## Lint

```sh
swiftformat .          # fixes formatting
swiftlint --strict     # must report 0 violations
```

## Pull requests

`master` is protected. Open a PR from a branch. CI must pass `lint` and `test` before merging. See [docs/ROADMAP.md](docs/ROADMAP.md) for the task list; each task is one PR.

## Releasing

Signing uses [fastlane match](https://docs.fastlane.tools/actions/match/): the App Store certificate and profile are stored encrypted in a private certificates repo. Ruby comes from `.ruby-version`; install the pinned fastlane with `bundle install`.

Copy `fastlane/.env.example` to `fastlane/.env` and fill it in (it is git-ignored). Then:

```sh
# Once, to create the certificate and profile. Needs write access to the certificates repo.
bundle exec fastlane certificates

# Build, sign and upload. Regenerates the project and switches the app target to the match profile.
bundle exec fastlane release version:0.1.0 destination:testflight notes:"What's new"
```

The version you pass sets `MARKETING_VERSION`. The build number is the latest TestFlight build + 1, across all versions. Run `xcodegen generate` afterwards to get automatic signing back for development.

### From GitHub Actions

Actions → **Release** → Run workflow on `master` (it doesn't re-run CI, since every merge passed it), with a version, a destination (`testflight` or `app-store-review`) and release notes. The workflow:

1. checks the version is `X.Y.Z` and greater than the last `v*` tag
2. runs `fastlane release` in the `production` environment, which holds the secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64`, `MATCH_PASSWORD`, `MATCH_GIT_URL`, `MATCH_DEPLOY_KEY`)
3. tags `v<version>` and creates a GitHub Release with the notes and the zipped dSYMs

### App Store screenshots and metadata

```sh
bundle exec fastlane screenshots   # UITests/ScreenshotTests on the demo library → fastlane/screenshots (git-ignored)
bundle exec fastlane metadata      # uploads fastlane/metadata and the screenshots; no build, no review
```

Screenshots are 6.9" (iPhone 17 Pro Max), the only iPhone size App Store Connect requires. Covers are the generated placeholders, so no artwork rights are involved. `fastlane/metadata/en-US` holds the listing text, one file per field (`description.txt`, `keywords.txt`, `subtitle.txt`, `support_url.txt`, `privacy_url.txt`, …), in [deliver's layout](https://docs.fastlane.tools/actions/deliver/#available-metadata-folder-options).

### Privacy

`App/Resources/PrivacyInfo.xcprivacy` and `Widgets/PrivacyInfo.xcprivacy` declare no tracking and no collected data. The app's manifest lists the required-reason APIs it calls (`UserDefaults`, file timestamps, free disk space for import checks and the storage screen). Add a reason there when new code calls another API from [Apple's list](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api).

App Store Connect → App Privacy is answered once by hand: **Data Not Collected**.
