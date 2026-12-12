# Penknife

Penknife is an iPhone app that collects small everyday utilities in one
place: cleaning links, converting text, generating passwords, making and
reading QR codes, removing photo metadata, converting images, picking
colors, working with PDFs, checking a network connection and compressing
videos. Each tool works inside the app, and most also work from the share
sheet and from Shortcuts. All processing happens on the device.

- App Store: https://apps.apple.com/app/id6828233319
- Website: https://novruzoff.dev/penknife

## Tools

- **Link Cleaner**: removes tracking parameters from links.
- **Text Tools**: counts text; converts case (upper, lower, title, sentence, camel, Pascal, snake, kebab, constant); formats and minifies JSON; encodes and decodes Base64 and URLs; decodes JWTs; hashes with MD5, SHA-1, SHA-256, SHA-384 and SHA-512.
- **Password Generator**: generates passwords, and passphrases from the EFF Large Wordlist; copies them to the clipboard marked as sensitive.
- **QR Studio**: creates QR codes for links, text, Wi-Fi networks and contacts, and scans them with the camera or from a photo.
- **Photo Privacy**: removes location, camera and other personal metadata from photos, and shows what each photo contains.
- **Image Tools**: converts photos to JPEG, HEIC or PNG, and resizes and compresses them.
- **Color Picker**: picks colors from a photo; converts between HEX, RGB, HSL, HSB, OKLCH and Display P3; checks WCAG contrast; keeps a saved palette.
- **PDF Tools**: merges PDFs; edits pages (reorder, delete, rotate); compresses; converts images to a PDF and a PDF to images; opens a copy in Markup to sign or annotate. Password-protected PDFs are supported, and passwords are never saved.
- **Network Tools**: inspects an HTTPS address (status, redirects, headers, timing, TLS and certificate), looks up DNS records, times TCP connections, and shows the device's current network status.
- **Video Compressor**: makes videos smaller with HEVC or H.264 at a chosen quality and resolution, and removes location data.

## System integration

- **Share extension**: links, text, images, PDFs and videos shared from other
  apps are offered to the tools that accept them. Long work, such as large
  PDF compression or video compression, is handed to the app as a job.
- **Jobs**: long-running work runs in the app as a job with saved progress,
  using a continued processing background task, and posts a notification
  when it finishes. Interrupted jobs start again from the beginning.
- **App Intents and Shortcuts**: twelve intents (Clean Link, Transform
  Text, Generate Password, Create QR Code, Remove Photo Location, Convert
  Image, Convert Color, Pick Color From Image, Merge PDFs, Images to PDF,
  Look Up DNS and Compress Video), ten of which are offered as App
  Shortcuts with Siri phrases.
- **iPhone Duo and wide layouts**: on regular width the Tools, Search and
  Jobs tabs show the list and the selected item side by side, and Text
  Tools shows input beside the result. The open tool keeps its input and
  results when the width changes or the device folds. Toolbar items have
  priorities for the side bars on the outer display, and the QR code, the
  Color Picker photo and the PDF page grid keep clear of the fold. The Duo-specific
  APIs need iOS 27; on iOS 26 those views keep their standard layout.

## Privacy

- Everything is processed on the device. Files are never uploaded.
- No accounts, no analytics, no tracking, and no third-party dependencies.
  The privacy manifests declare no collected data and no tracking.
- The only network access is in Network Tools, and only when the user runs
  a check, to the host they entered or shared.

## Architecture

The code is split between a local Swift package and two thin targets.

**PenknifeKit** (`Packages/PenknifeKit`, Swift 6 language mode):

- `PenknifeCore`: the tool model (`ToolEngine`, `ToolDescriptor`,
  `ToolRegistry`), inputs, outputs and options, share item classification,
  settings, scratch and work folders, and the job store and runner.
- `PenknifeUI`: shared SwiftUI components, tool sessions that keep a tool's
  state across layout changes, and adaptive layout helpers.
- `PenknifeIntents`: shared support for App Intents (settings, work folders,
  files in and out).
- `PhotoMetadata`: reading, stripping and verifying photo metadata, used by
  Photo Privacy and Image Tools.
- One target per tool under `Sources/Tools`. Larger tools are split into an
  engine with no SwiftUI (`ImageTools`, `ColorTools`, `PDFTools`,
  `NetworkTools`, `VideoCompressor`) and a UI target (`...UI`).
- `PenknifeAppIntents`: every tool's App Intents, linked only by the app,
  so each action appears once in Shortcuts.
- `PenknifeTools`: `ToolCatalog`, the list of all tool engines.

**App targets** (`Penknife.xcodeproj`):

- `Penknife`: the app, with the Tools, Search, Jobs and Settings tabs, job
  execution, and the App Shortcuts provider.
- `ShareExtension`: the share sheet entry point. It classifies shared
  items and shows the tools that accept them.

**Registering a tool**: each tool implements `ToolEngine` once, with a
static `ToolDescriptor` (ID, title, summary, symbol, category, accepted
share item kinds and limits, whether it has an in-app screen) and a
`run(_:options:context:)` method used by the share sheet and jobs. Adding
the engine to `ToolCatalog.engines` makes it available in the app, the
share extension and search; `ToolRegistry` orders tools by category and
rejects duplicate IDs. Tools also expose typed APIs for in-app use.

**Testing**:

- Package tests: Swift Testing, one test target per module group
  (12 targets, for example `ColorToolsTests`, `PDFToolsTests`), including
  checks that each module's strings come from its own string catalog.
- App tests: `PenknifeTests` (Swift Testing) for navigation, jobs and
  support text.
- UI tests: `PenknifeUITests` (XCTest).

## Requirements

- Xcode 27 or later (the project was created with Xcode 27.0, and the
  package uses Swift tools 6.2).
- iOS 26.0 or later, iPhone only.
- No package dependencies to resolve.

## Building

1. Open `Penknife.xcodeproj` in Xcode.
2. Choose the `Penknife` scheme and an iPhone simulator, then build and run.
   To run on a device, set your own team and bundle identifiers, since the
   app group and bundle IDs are tied to the original team.

From the command line:

```sh
xcodebuild -project Penknife.xcodeproj -scheme Penknife -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -jobs 4 build
```

## Running tests

Run only the targets you changed, on one simulator, with parallel testing
off and the job count capped. Shut the simulator down afterwards.

App or UI tests:

```sh
xcodebuild test -project Penknife.xcodeproj -scheme Penknife \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:PenknifeTests -parallel-testing-enabled NO -jobs 4
```

Package tests (from `Packages/PenknifeKit`):

```sh
cd Packages/PenknifeKit
xcodebuild test -scheme PenknifeKit-Package \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:ColorToolsTests -parallel-testing-enabled NO -jobs 4
```

Then:

```sh
xcrun simctl shutdown all
```

## License

All rights reserved. The source is published for reference only; see
[LICENSE](LICENSE). Third-party material and its licenses are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
