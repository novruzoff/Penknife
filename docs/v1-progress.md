# Penknife v1 completion: progress log

Branch `v1-completion`, started from `main` at 7de2cd5. Phases run in order;
each ends with the full gate green and one commit. If context is lost,
re-read this file and `git log` first.

Gate (every phase): package tests, app tests (iPhone 18 Pro Simulator,
parallel testing off), Release builds of Penknife and ShareExtension for
generic iOS, zero new compiler warnings, `xcrun simctl shutdown all`.

Baseline before Phase 1: one failing package test (`emptyFileIsRejected`,
iOS 27.2 ImageIO reports `unreadableFile`), zero compiler warnings. The
build log always contains eight `appintentsmetadataprocessor` notices
("Metadata extraction skipped, no AppIntents.framework dependency found");
these are tool notices, not compiler warnings, and are Phase 7's subject.

| Phase | Status | Commit |
|---|---|---|
| 1 Small fixes | done | efc41f9 |
| 2 Jobs | done | 396c26a |
| 3 Color Picker | done | d3fe31f |
| 4 PDF Tools | done | 5ae3ae3 |
| 5 Network Tools | done | 1fee12b |
| 6 Video Compressor | done | a712aae |
| 7 App Intents | done | 490fb1a |
| 8 Polish | done | see the completion report |

---

## Phase 1: Small fixes

Commit: `fix: harden empty-file handling and share-sheet image decoding`,
efc41f9. (Each phase's hash is filled in by the next phase's commit, since
a commit cannot contain its own hash.)

### a) Empty and unreadable files

- New `PenknifeCore/Files/InputFileCheck.swift`: `problem(at:)` returns
  `.unreadable` (missing, a folder, no read permission) or `.empty` (zero
  bytes) before any framework opens the file. It reads existence, type,
  `isReadableFile` and `URLResourceKey.fileSizeKey` only; no timestamps, so
  no required-reason API is involved.
- Used first in `PhotoMetadata/ImageFile.openSource(at:)` (Photo Privacy,
  metadata summary) and `ImageProcessor.openSource(_:)` (Image Tools).
  Zero bytes maps to `notAnImage`, unreadable to `unreadableFile`, on every
  iOS version. Future engines (PDF, video) reuse it.
- Tests: `InputFileCheckTests` (bytes, zero bytes, missing, folder, mode
  000), Image Tools empty and mode-000 files, Photo Privacy folder input;
  the existing `emptyFileIsRejected` passes again.

### b) Share-sheet fallback: power-of-two reductions

- `ShareSheetSizeLimit` now works per image. An image whose chosen output is
  over the 16 MP budget uses the smallest divisor 2, 4, 8 ... (up to 64)
  whose output fits; its long edge becomes `longEdge / divisor`, rounded
  down. Images that fit keep the chosen size. The fixed
  `shareExtensionFallbackLongEdge` (4096) is gone.
- `ImageProcessor.process(_:optionsForFile:...)` takes options per file;
  the engine (share-extension host) and `ImageToolsModel.effectiveOptions(for:)`
  use it. Saved options are never changed (existing test kept).
- Notice: one reduced image names its size ("Using 4032 × 3024 px here to
  stay within the share sheet's 16 MP limit. Full size is available in the
  app."); several say "half their width and height", or "... or less" when
  some need 1/4 or smaller.
- Tests: divisor table (24, 48 MP, two squares, portrait, 108 MP -> 1/4,
  300 MP strip -> 1/8, odd edges), the full resize table, a mixed batch of
  12/24/48/108 MP, model runs for 24/48 MP JPEG and HEIC, square, mixed
  12 + 48 MP batch, engine in extension and app hosts, notices.

Why power-of-two: ImageIO's `CGImageSourceCreateThumbnailAtIndex` decodes
JPEG and HEIC at a reduced scale only at 1/2, 1/4, 1/8 of the source;
other sizes decode the full bitmap first. Comment in
`ShareSheetSizeLimit.swift`.

Peak memory, iOS 27 Simulator (iPhone 18 Pro, iOS 27.2 runtime). Method:
a standalone simulator executable (`xcrun simctl spawn`) that does exactly
ImageProcessor's decode (thumbnail, FromImageAlways, WithTransform,
MaxPixelSize, ShouldCache false) and one encode at quality 0.8 to the same
type, one fresh process per run, reading `task_vm_info.ledger_phys_footprint_peak`.
Fixtures: gradient images written by ImageIO. Three runs each, range shown.

| Source | Before: 4096 px | After: power of two | Output after |
|---|---|---|---|
| 24 MP HEIC (5712 × 4284) | 162–193 MB | 119–124 MB | 2856 × 2142 |
| 24 MP JPEG | 183–196 MB | 75 MB | 2856 × 2142 |
| 48 MP HEIC (8064 × 6048) | 175–180 MB | 149–174 MB | 4032 × 3024 |
| 48 MP JPEG | 276–286 MB | 145 MB | 4032 × 3024 |

Decode only (no encode), to separate the two costs: 48 MP HEIC 163 MB at
4096 px vs 65 MB at 4032 px and 21 MB at 2016 px; 48 MP JPEG 276 MB vs
145 MB vs 40 MB; 24 MP HEIC 30 MB at 2856 px. So the HEIC decode is now
subsampled, and the remaining HEIC peak is the Simulator's HEVC encoder for
a 12 MP output.

Open question (needs a device): 48 MP sources still peak around 145 MB
(JPEG) and 150–175 MB (HEIC) on the Simulator. The Simulator encodes HEIC in
software, and devices use the hardware encoder, so device numbers should be
lower, but the share extension memory limit is not published. If a 48 MP
share is terminated on device, lowering `shareExtensionPixelBudget` to
8 MP makes 48 MP sources use 1/4 (2016 × 1512: 40 MB JPEG, 62–67 MB HEIC on
the Simulator) while 24 MP stays at 1/2. Measure with Instruments
(Allocations, share extension process) on a 48 MP iPhone before release.

### c) Export compliance

- `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO` on the Penknife target,
  Debug and Release, through the existing generated-Info.plist build
  settings. Verified in the built Release `Penknife.app/Info.plist`
  (`ITSAppUsesNonExemptEncryption = false`). Citation: build setting
  `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption` (Boolean) in Xcode 27.2
  `SWBCore.framework/.../CoreBuildSystem.xcspec`. Penknife uses only
  OS-provided encryption (HTTPS through URLSession, from Phase 5).

### Decisions and notes

- `SharedItemClassifier` (PenknifeCore) holds the share selection order;
  `ShareSession.swift` only applies it. Phases 4 and 6 need PDFs and movies
  selected; that change goes in `SharedItemClassifier` with URL, image and
  text results unchanged, and `ShareSession.swift`'s classification and
  selection stay as they are.
- No Localizable.xcstrings exists yet in any target; the app and extension
  use `LOCALIZATION_PREFERS_STRING_CATALOGS` and package strings use
  `String(localized:)`. Catalogs are added in Phase 8 (or earlier per
  target when a phase adds many strings).

---

## Phase 2: Heavy job system and Jobs tab

Commit: `feat(jobs): add background job store, share handoff and Jobs tab`, 396c26a.

### Built

- `PenknifeCore/Jobs/Job.swift`: `Job` (id, tool ID, `createdAt`, state
  pending/running/done/failed/cancelled, progress, options, input and
  output files with name, type, size and input kind, error summary,
  `finishedAt`; Codable, Sendable, `schemaVersion` 1). `JobLink` builds and
  parses `penknife://job/<uuid>`.
- `FileJobStore` (actor) in the App Group container's `Jobs/` folder: one
  folder per job with `job.json`, `inputs/`, `outputs/`. A new job is built
  in `.staging/` and renamed into place, so the app never sees a half-copied
  job; `job.json` is written with `.atomic`. Folders use
  `completeUntilFirstUserAuthentication` and are excluded from backup.
  A missing, damaged or newer-schema `job.json` moves the folder to
  `.unreadable/` and it is reported in the listing (deletable from the
  Jobs tab); it never crashes or stops other jobs.
- Purge (`FileJobStore.purge()`, called at launch): finished jobs whose
  `finishedAt` is more than 7 days ago, and staging folders older than a
  day (their names carry the creation second, as `WorkDirectory` does).
  Pending and running jobs are never purged. Times come only from
  `job.json` and directory names, so no file-timestamp API is used and
  no required-reason entry was added.
- `JobRunner` (actor): runs pending jobs oldest first, one at a time.
  The engine writes into a `run-<uuid>` folder inside the job; on success
  its files move to `outputs/`, on failure or cancel the run folder is
  deleted (no partial outputs). Progress arrives through the new optional
  `ToolContext.progress` (`EngineProgress`, clamped 0...1; not named ProgressReporter, which Foundation now declares) and is saved in
  1% steps. `cancel` (user: cancelled), `interrupt` (system expiry: back to
  pending), `retry` (failed/cancelled to pending), `delete` (stops it
  first), `recoverInterrupted` (a job saved as running by a terminated app
  goes back to pending). Text and link outputs are written to a `.txt`.
- `JobHandoff` + `JobNotifying`/`SystemJobNotifier`: the extension copies
  the inputs into a pending job, asks for notification permission only
  while it is undetermined (i.e. at the first handoff), and posts "Ready to
  finish in Penknife" with the job link in `userInfo`. Denied, unavailable
  or a failed post gives "Open Penknife to finish".
- Share extension: `ShareSession.handOff(_:inputs:options:)` (new handoff
  path only; classification and selection untouched) and
  `JobHandoffView`, shown instead of a tool screen when the tool's share
  weight is `.heavy` (decided in `ShareRootView`).
- App: `Penknife/Info.plist` (merged with the generated plist, excluded
  from the synchronized group like the extension's) registers the
  `penknife` URL scheme and `BGTaskSchedulerPermittedIdentifiers`
  `$(PRODUCT_BUNDLE_IDENTIFIER).jobs.*`. `AppDelegate` is the notification
  center delegate (set in `didFinishLaunching`, as UNUserNotificationCenter.h
  requires) and forwards the link; `.onOpenURL` handles typed links. Both
  switch to the Jobs tab and push the job.
- Jobs tab: list (tool, input name, state, progress, size, age),
  unreadable section, `ContentUnavailableView` when empty; detail with
  Share, Save to Files (`ExportedFile`, new in PenknifeUI), Save to Photos
  (add-only shared saver, only when every output is a photo or video),
  Cancel, Retry, Delete with confirmation. `JobsModel` refreshes on every
  activation and follows the runner.
- `PhotoLibrarySaver` now adds videos as `.video` resources and words its
  summary for photos, videos or items. The add-only usage text changed to
  "Penknife adds the photos and videos you choose to save. It cannot see
  the rest of your photo library." (app and extension).

### Running strategy (decision)

`BGContinuedProcessingTask`, iOS 26, BackgroundTasks. Cited from the
iOS 27.2 SDK: `BGTaskRequest.h` (`BGContinuedProcessingTaskRequest`,
`initWithIdentifier:title:subtitle:` "on behalf of the currently
foregrounded app", wildcard identifier `<MainBundle>.<SemanticContext>.*`,
`SubmissionStrategy.fail/.queue`, GPU needs the
`com.apple.developer.background-tasks.continued-processing.gpu`
entitlement), `BGTask.h` (`BGContinuedProcessingTask` must report progress
through `NSProgressReporting`; may be expired), `BGTaskScheduler.h`
(continued-processing registrations are exempt from the at-launch rule;
registering an identifier twice ends the app; `Unavailable` on the
Simulator; `submitTaskRequest(_:)` async is iOS 27, `submit(_:)` deprecated
from iOS 27). Apple documentation (Xcode documentation search) requires a
`UIBackgroundModes` entry only for app refresh (`fetch`) and processing
tasks, so none was added.

It fits: a handoff is user-initiated work. The app submits a request with
a fresh identifier and `.fail` strategy whenever it becomes active with
pending jobs (`JobExecution`); its progress mirrors the running job.
Expiry interrupts the job back to pending. When the system refuses (always
on the Simulator; or background work off, or the system busy), the queue
runs while the app is active and resumes at the next activation. GPU is
not requested (no entitlement). The extension cannot use it: the request
belongs to the foreground app, which is the host app during a share.

### Tests

`JobTests` (25 test functions with `FakeHeavyEngine`, `Gate`, `TestClock`,
`FakeNotifier`, no sleeps): handoff copies and notifies; permission asked
once; denied and failed post say open the app; failed copy leaves no job;
unique input names; persistence across store re-open; newest-first;
run with progress and outputs; one at a time, oldest first; cancel deletes
partial output; cancel pending; failure then retry; missing tool; system
interrupt back to pending; terminated-app recovery; delete while running;
7-day purge; staging purge; damaged, newer-schema and missing `job.json`;
job links; text outputs; progress clamping. `PhotoLibrarySaverTests`:
video and mixed wording, which files can go to Photos. App tests:
`JobsModelTests` (link routing, store read). UI test: Jobs tab opens.

### Notes

- `ToolContext` gained `progress` with a default, so existing callers and
  engines are unchanged.
- Not testable on the Simulator: the continued processing task itself, the
  notification prompt and tap. They are on the device checklist.

---

## Phase 3: Color Picker

Commit: `feat(color-picker): add Color Picker with contrast checker`, d3fe31f.

### Built

- Targets `ColorTools` (engine, no SwiftUI) and `ColorToolsUI`. Not named
  `ColorPicker`: a module of that name clashes with SwiftUI's `ColorPicker`
  view in the UI target. Tool ID `colorPicker`, title "Color Picker".
- Descriptor: category `.media` (decision: colors are mostly picked from
  photos; `.developer` was the alternative, for the snippets), share
  `.image`, maxItems 1, `.light`, `.free`. Registered in `ToolCatalog`,
  `ToolScreenFactory` and the share factory.
- `ColorValue` (sRGB or Display P3, gamma-encoded, alpha) and
  `ColorConversion`: sRGB transfer curve, CSS Color 4 RGB/XYZ matrices for
  sRGB and Display P3 (rational form; verified in this run to be exact
  inverses that map white to D65 0.9505/1/1.0891), OKLab/OKLCH (Ottosson
  2020), HSL (CSS Color 4) and HSB.
- `GamutMapping`: in-sRGB test and nearest sRGB color by the CSS Color 4
  gamut mapping (binary search on OKLCH chroma, deltaE OK 0.02 JND, clip).
- `ColorParser`: HEX `#RGB`/`#RRGGBB`/`#RRGGBBAA` (with or without `#`),
  `rgb()/rgba()` or bare `r g b` (0 to 255, optional alpha), `hsl()/hsla()`
  or `h s% l%`. Three bare numbers without `%` are RGB.
- `ColorDescription`: HEX, RGB, HSL, HSB from the color, or from its
  nearest sRGB color when outside sRGB (said on screen); OKLCH and
  `color(display-p3 ...)` from the exact color; SwiftUI `Color(.sRGB|.displayP3, ...)`
  and `UIColor(red:...)`/`UIColor(displayP3Red:...)` snippets.
- `ContrastResult`: WCAG 2.x ratio and AA/AAA for normal and large text;
  measured in sRGB; transparent text blended over an opaque background.
- `PixelSampler`: decodes once (ImageIO thumbnail with transform, so
  orientation is applied) into an 8-bit RGBA bitmap in the image's own
  space when it is sRGB or Display P3, so a pixel is the file's exact value;
  other spaces are converted to Display P3 and the screen says so. Photos
  over 24 MP (app) or 16 MP (share sheet) are decoded at the smallest
  power-of-two reduction that fits, stated on screen. 3 × 3 average in
  linear light.
- Screens: photo from PhotosPicker or Files (copied into the model's
  `ScratchDirectory`), shared image in the extension (read in place);
  tap/drag with an 11-pixel loupe; VoiceOver adjustable action plus Move
  Up/Down; system `ColorPicker` and a text field; every value with Copy;
  Contrast Checker with swap, "Use Picked Color" and a live preview; saved
  palette with reorder (Edit) and delete. Stale loads are discarded by a
  generation token.
- Settings (all new keys): `penknife.colorPicker.palette`,
  `penknife.colorPicker.average3x3`, `penknife.colorPicker.contrastText`,
  `penknife.colorPicker.contrastBackground`. The palette holds at most 100
  colors; saving a color already there moves it to the top.
- The contrast preview and color swatches draw the chosen colors inside
  their own boxes; that is the content being checked, not a screen
  background.

### Tests (`ColorToolsTests`, 39 test functions)

OKLCH of red, green, blue and #FF8800 against reference values (computed
independently in Python in this run and matching CSS Color 4's published
`oklch(0.628 0.2577 29.23)` for red); HSL/HSB known values; OKLCH, P3,
HSL and HSB round trips; hue wrap; P3 primaries outside sRGB and mapped
inside with hue kept; sRGB colors unchanged; WCAG black/white 21:1, same
color 1:1, #767676 4.54 (AA pass) and #777777 4.48 (AA fail), alpha
blending; 16 valid and 14 invalid inputs; formats and snippets; exact
pixels, P3 image, converted space, linear 3 × 3 average including a
corner, TIFF orientation 6, power-of-two reduction, empty/missing/non-image
files; engine for text, image point and bad input; descriptor; palette
add/dedupe/limit/move/delete/persistence; model picking, scratch deletion,
stale load discarded (held decoder), typed entry. UI test opens Color
Picker.

---

## Phase 4: PDF Tools

Commit: `feat(pdf-tools): add PDF Tools`, 5ae3ae3.

### Built

- Targets `PDFTools` (PDFKit, Core Graphics, ImageIO; no SwiftUI) and
  `PDFToolsUI`. Tool ID `pdfTools`, category `.documents`, share `.pdf` and
  `.image`, maxItems 20, `.light`, `.free`.
- `PDFProcessor`: merge (in the order given), edit (one list of page
  edits covers extract, delete, reorder and rotate; rotation added to the
  page's own and normalized), images to PDF (Fit Image at the image's DPI,
  72 when none; A4 595.28 × 841.89 pt; US Letter 612 × 792 pt; margins 0,
  18, 36, 72 pt; EXIF orientation applied; landscape images get landscape
  paper; images without alpha embedded as JPEG), PDF to images (PNG or
  JPEG at 72, 150 or 300 dpi; rotation applied; pages capped at 16 MP),
  compress. Every output goes to a hidden staging file and is renamed when
  complete; work checks cancellation between pages; partial image sets
  are deleted.
- Names: source name plus `-merged`, `-edited`, `-extracted`,
  `-compressed`, `-flattened`, `-page-01`; "-2" and so on on collision.
- Passwords: a locked PDF shows "Enter Password"; the password is used in
  memory only while the screen is open, never saved to settings or job
  files (so locked PDFs are never compressed as jobs). The result says
  "The new file is not password-protected." Owner restrictions are
  honoured: page changes need `allowsDocumentAssembly`, compression
  `allowsDocumentChanges`, PDF to images `allowsCopying`, unless unlocked
  with the owner password.
- No password setting for outputs in v1 (decision): PDFKit's
  `PDFDocumentOwnerPasswordOption`/`UserPasswordOption` do not let Penknife
  choose or state the encryption strength, so offering "protect with a
  password" could promise more than it delivers; it can be added once that
  is verified.
- Screens (`PDFToolsView` lists the five operations, each with its own
  model): Merge PDFs (reorder with Edit), Edit Pages (thumbnail grid with
  selection, Turn Left/Right, Delete, Extract Selected, Reorder sheet that
  works with VoiceOver, Undo All, Save as New PDF), Images to PDF (Photos
  or Files, reorder, page size and margins), PDF to Images (format and
  resolution), Compress (with opt-in "Flatten Pages to Images", labelled
  as removing selectable text). Page count and size are shown before
  and after for every PDF result. Outputs: Share, Save to Files.
- Share sheet: images go straight to Images to PDF; one PDF offers Edit
  Pages, PDF to Images, Compress; several offer Merge, PDF to Images,
  Compress.
- Settings: `penknife.pdfTools.imagesToPDF`, `penknife.pdfTools.toImages`.

### Compression (decision, with measurement)

`PDFDocumentSaveImagesAsJPEGOption` and
`PDFDocumentOptimizeImagesForScreenOption` (PDFDocument.h, iOS 16.4:
"images will be saved using JPEG encoding" / "the resolution of images
will be limited to a resolution appropriate for screen display").
Measured in this run on the iOS 27.2 Simulator with a 6.06 MB test PDF:
writing the opened document with either or both options gives 6.06 MB
(PDFKit writes an unchanged document back as it is); copying the pages
into a new `PDFDocument` and writing that with both options gives 1.20 MB,
with the page text still extractable. So compression rebuilds the
document, keeping `documentAttributes`; the outline (bookmarks) is not
kept, and the screen says so. Rasterizing is a separate, opt-in path.

Job threshold (decision): compression of inputs totalling 50 MB or more,
or 200 pages or more, runs through the Phase 2 job system: from the share
sheet by handoff with the notification, in the app by creating the job
and posting `JobQueueSignal` (new in PenknifeCore), which `JobsModel`
observes to start it at once. `PDFToolsEngine.run` with operation
`compress` is what the job runner calls.

### Share extension activation rule

`ShareExtension/Info.plist` `NSExtensionActivationRule` is now a predicate
string (no TRUEPREDICATE). Every extension item must have at most 1 web
URL (`public.url` that is not `public.file-url`, as
`NSExtensionActivationSupportsWebURLWithMaxCount` meant), at most 10
`public.image`, at most 20 `com.adobe.pdf`, at most 1 `public.movie`; and
at least one item must hold one of those or `public.plain-text`:

```
SUBQUERY(extensionItems, $item,
  SUBQUERY($item.attachments, $a, ANY $a.registeredTypeIdentifiers UTI-CONFORMS-TO "public.url"
    AND NOT (ANY $a.registeredTypeIdentifiers UTI-CONFORMS-TO "public.file-url")).@count <= 1
  AND SUBQUERY($item.attachments, $a, ANY $a.registeredTypeIdentifiers UTI-CONFORMS-TO "public.image").@count <= 10
  AND SUBQUERY($item.attachments, $a, ANY $a.registeredTypeIdentifiers UTI-CONFORMS-TO "com.adobe.pdf").@count <= 20
  AND SUBQUERY($item.attachments, $a, ANY $a.registeredTypeIdentifiers UTI-CONFORMS-TO "public.movie").@count <= 1
).@count == extensionItems.@count
AND SUBQUERY(extensionItems, $item,
  SUBQUERY($item.attachments, $a,
    (web URL as above) OR ... "public.plain-text" OR ... "public.image"
    OR ... "com.adobe.pdf" OR ... "public.movie").@count >= 1
).@count >= 1
```

Text: the old `NSExtensionActivationSupportsText` names no type. I first
tried `public.text`, but `public.vcard` conforms to it, so contact cards
would activate Penknife, which cannot read them; the rule uses
`public.plain-text`, which is what `ShareSession` loads. A share of only
rich text without a plain-text copy no longer activates Penknife (it could
not be used before either). Limits are per extension item; tool
`maxItems` still applies to the whole share.
`ShareActivationRuleTests` loads the predicate from the repository's
Info.plist and evaluates it against 21 shapes of share (links, Safari
page, text, rich text, 1/10/11 photos, photos with caption, 1/20/21 PDFs,
a Files PDF, 1/2 movies, contact, file URL only, nothing, two items).

### Share selection

`SharedItemClassifier.selection` order is now URL, image, text, PDF,
movie (was URL, image, text). Every share holding a link, image or text is
selected exactly as before, including "text plus movie uses text" (an
existing test). Only PDF-only and movie-only shares, unsupported before,
are new. `ShareSession` gained loading for PDFs (file, or data) and
movies (file only); its classification and selection calls are unchanged.

### Other changes

- `ProgressReporter` (Phase 2) was renamed `EngineProgress`: Foundation in
  the iOS 26 SDK declares a `ProgressReporter` type, which made the name
  ambiguous in any file importing PDFKit.

### Tests (PDFToolsTests, 30 test functions; core +2 files)

Merge order and no staging leftovers; merge refuses one PDF and a
damaged one; extraction order; delete/reorder; rotation 90/-90/450;
normalization; A4 and Letter turned to match portrait/landscape images;
fit-image size at 72 and 144 dpi; EXIF orientation 6; unreadable image
skipped and named; PDF to images count and pixel size at 72/150/300 dpi;
JPEG and rotated pages; 16 MP cap; compression shrinks an image-heavy PDF
and keeps text; flattening removes text; job threshold; password
detection, wrong password, unlocked merge; one damaged PDF in a
compression batch fails alone; engine merge and images to PDF; engine
refusals; cancellation leaves no images; descriptor; model import and
removal; locked PDF unlock; damaged PDF marked; run publishes outputs;
change during a run discards the result; page editor; a compression job
through `JobRunner` end to end. Core: activation rule, selection order.
UI test opens PDF Tools.

---

## Phase 5: Network Tools

Commit: `feat(network-tools): add Network Tools`, 1fee12b.

### Built

- Targets `NetworkTools` (URLSession, Security, Network, dnssd; no SwiftUI)
  and `NetworkToolsUI`. Tool ID `networkTools`, category `.network`, share
  `.url` and `.text`, maxItems 1, `.light`, `.free`. A shared link opens the
  HTTPS Inspector filled in, shared text opens DNS Lookup; neither runs
  until Run is tapped.
- HTTPS Inspector (`HTTPInspector`): https only; typed `http://` and
  redirects to http are explained as blocked by App Transport Security
  (ATS untouched: no ATS keys in any Info.plist). Status, redirect chain
  (`willPerformHTTPRedirection`, up to 10), headers sorted by name, timing
  from `URLSessionTaskMetrics` (DNS, connect, TLS, first byte, total),
  negotiated TLS version, and the certificate chain from
  `SecTrustCopyCertificateChain` (SecTrust.h) while returning
  `.performDefaultHandling`, so the system's trust decision is unchanged.
  The request stops after the headers (`bytes(for:delegate:)`, then the
  task is cancelled), so large files are never downloaded. Ephemeral
  session per inspection, no cookies or cache, 15 s request timeout.
- Certificate details: validity from `SecCertificateCopyNotValidBeforeDate`
  and `SecCertificateCopyNotValidAfterDate` (SecCertificate.h, iOS 18);
  iOS has no public API for the issuer's display name or SANs
  (`SecCertificateCopyValues` is macOS only; SecCertificate.h on iOS points
  to it for display names), so subject, issuer and SANs (DNS names, IP
  addresses) are read from `SecCertificateCopyData` DER by `X509Reader`, a
  read-only parser. Nothing is verified by it.
- DNS Lookup: A, AAAA, CNAME, MX, TXT, NS with `DNSServiceQueryRecord`
  (dns_sd.h, module `dnssd`) using `kDNSServiceFlagsTimeout` and
  `kDNSServiceFlagsReturnIntermediates` (so "no such record" ends at once),
  answers of other types (intermediate CNAMEs) skipped, rdata parsed by
  `DNSRecordParser`, 10 s timeout, cancellable.
- TCP Latency: 5 sequential `NWConnection` TCP connects to the host's
  first resolved address and a port, each timed to `.ready` with a 5 s
  timeout; min/avg/max and failed samples. Not called ping; the screen
  says iOS apps cannot send ICMP.
- Network Status: one `NWPathMonitor` update on tap: status, interfaces,
  IPv4/IPv6/DNS support, expensive, Low Data Mode. No Wi-Fi SSID.
- Errors in plain language (`NetworkToolsError`); every result has Copy
  and Share (text). `NetworkRun` gives each check a generation token, so
  a cancelled or replaced check never shows its result.

### Local network (decision)

No `NSLocalNetworkUsageDescription`, no Bonjour keys. Anything that could
make iOS show the Local Network prompt is refused before any traffic:
`HostInput` rejects `localhost`, `.local`, single-label names and private,
link-local, loopback, ULA, multicast and broadcast literals; HTTPS and TCP
resolve the name first (`getaddrinfo`) and refuse if any address is not an
internet address (`AddressPolicy`), then TCP connects to the checked
address itself. Traceroute and LAN scanning are not offered (they need raw
sockets or local network access). DNS queries for unicast names go through
the system resolver; `.local` names, which would use multicast DNS, are
refused. The Simulator does not enforce local network privacy, so "no
prompt appears" is on the device checklist.

### Compiler note

The async forms of `urlSession(_:task:willPerformHTTPRedirection:newRequest:)`
and `urlSession(_:task:didReceive:)` crash the Swift 6.4.2 compiler (SIL
emission of their Objective-C thunks, with this package's upcoming
features); the completion-handler forms are used instead, with a comment.

### Tests (NetworkToolsTests, 23 test functions, no live network)

Valid, invalid and local hosts (12 local cases); address policy incl.
IPv4-mapped IPv6 and CGNAT; rdata for every type and damaged data; lookup
results and report; missing name and timeout; http and ftp refused;
private resolution refused; redirect chain, status and headers through a
stub `URLProtocol`; redirect to http; timeout/offline/refused mapping;
untrusted certificate mapping; DER subject, issuer (long-form lengths)
and SANs built in code; damaged DER; TCP min/avg/max, failed samples,
all failing, bad port, private address; status report; engine for text
and links; descriptor; cancelled and failed `NetworkRun`. UI test opens
Network Tools.

---

## Phase 6: Video Compressor

Commit: `feat(video): add Video Compressor`, a712aae.

### API choice (decision)

`AVAssetReader` + `AVAssetWriter`, not `AVAssetExportSession`.
AVAssetExportSession.h offers presets and `fileLengthLimit` only, no bit
rate, so it could not give three quality levels or a size estimate that
means anything. AVVideoSettings.h: `AVVideoAverageBitRateKey`,
`AVVideoScalingModeKey` (the writer scales frames; `ResizeAspect`),
`AVVideoColorPropertiesKey` with `AVVideoColorPrimaries_ITU_R_2020`,
`AVVideoTransferFunction_ITU_R_2100_HLG` / `_SMPTE_ST_2084_PQ`,
`AVVideoYCbCrMatrix_ITU_R_2020`; VideoToolbox
`kVTProfileLevel_HEVC_Main10_AutoLevel`. HDR detection:
`AVMediaCharacteristic.containsHDRVideo`. The track's rotation is kept as
the writer input's `transform`, so frames are never turned. For HDR to
H.264 the reader uses a video composition with BT.709 color properties;
`AVMutableVideoComposition` is deprecated in iOS 26, so it is
`AVVideoComposition.Configuration(for:)` + `AVVideoComposition(configuration:)`
(AVFoundation.swiftinterface, iOS 26).

### Built

- Targets `VideoCompressor` (AVFoundation, VideoToolbox; no SwiftUI) and
  `VideoCompressorUI`. Tool ID `videoCompressor`, category `.media`, share
  `.movie`, maxItems 1, `.heavy`, `.free`.
- Options: quality High / Balanced / Small (0.08 / 0.05 / 0.03 bits per
  pixel per frame for HEVC, ×1.5 for H.264, never above the source's own
  rate, floor 100 kbps); resolution Original / 1080p / 720p / 480p (box
  turned for portrait, never upscaled, sides rounded down to even);
  codec HEVC (default) or H.264 ("Compatible"); keep sound; remove
  location and personal details (default on). Stored under
  `penknife.videoCompressor.options`.
- Estimated size before starting ((video + audio bit rate) × duration,
  +2%), labelled as an estimate; the real size is shown in the Jobs tab.
- Privacy: `AVMetadataItem.metadataItems(from:filteredBy: .forSharing())`
  (`metadataItemFilterForSharing`, AVMetadataItem.h) by default; the toggle
  keeps all metadata.
- HDR: HEVC keeps HDR (10-bit, BT.2020, source transfer function; Dolby
  Vision's extra metadata is not carried over); H.264 says "HDR not kept"
  and converts to standard range.
- Audio: AAC copied unchanged; other formats encoded to AAC 128 kbps.
  Output is a QuickTime `.mov` (keeps the metadata choice exactly);
  "<name>-compressed.mov".
- Always a job: in the app "Compress in Jobs" creates the job and posts
  `JobQueueSignal`, with "Show Job" opening `penknife://job/<id>`; in the
  share sheet `VideoCompressorShareView` chooses options and hands off
  through `ShareSession.handOff` (notification flow from Phase 2). Results:
  Jobs tab Share, Save to Files, Save to Photos (video, add-only).
- Cancellation: the copy loops check a flag set by the task cancellation
  handler; reader and writer are cancelled and the staging file deleted.

### Measurements (iOS 27.2 Simulator)

- Pure-noise frames (worst case): the Simulator's encoder overshoots its
  target heavily: a 1 s 852 × 480 Balanced clip came out at 546 KB against
  a 43 KB estimate; even the 12 Mbps fixture came out near 21 Mbps.
- Camera-like frames (moving gradient with grain), 2 s: estimate 87 KB,
  actual 137 KB (1.6×). The estimate test uses these and allows a factor
  of 4. Real footage on a device should be checked (device checklist).

### Tests (VideoCompressorTests, 15 test functions)

A generated 1280 × 720 H.264 movie with AAC audio and a QuickTime
location item: duration kept within 0.1 s, 480p gives 852 × 480, size
reduced, only the result left in the folder; 640 × 360 at 1080p not
upscaled; a rotated (portrait) source keeps its orientation at 720p and
480p; audio kept and removed; location removed by default and kept when
asked; HEVC and H.264 written; cancelling mid-way deletes the partial
output; output sizes (6 cases); bit rates by quality, codec and source
cap; estimate within 4×; options round-trip through a job; a full job
through `JobRunner` with progress 1; empty and damaged files; heavy
descriptor; screen model import, estimate and cleanup. UI test opens
Video Compressor. HDR cannot be generated on the Simulator: device
checklist.

---

## Phase 7: App Intents and App Shortcuts

Commit: `feat(intents): add App Intents and App Shortcuts for every tool`, 490fb1a.

### Metadata extraction (investigation and fix)

The "Metadata extraction skipped, no AppIntents.framework dependency
found" notice came from `appintentsmetadataprocessor` for every target
that did not link AppIntents, which was all of them: there were no
intents. Fix:
- each tool's engine target declares its intents and a public
  `AppIntentsPackage` (`<Tool>IntentsPackage`), so its metadata is
  extracted when it is built;
- the app target declares `PenknifeIntentsPackage: AppIntentsPackage`
  whose `includedPackages` lists all ten
  (AppIntents.swiftinterface: `protocol AppIntentsPackage { static var
  includedPackages: [any AppIntentsPackage.Type] }`), plus the
  `AppShortcutsProvider`.
Verified in the built Release `Penknife.app/Metadata.appintents/extract.actionsdata`:
all 12 intents are present and `autoShortcuts` has 10 entries. After the
change the only "skipped" notice in the gate logs is for
`PenknifeUITests`, which has no intents.

### Intents (each in its tool's engine target, calling the same typed API)

| Intent | Target | Calls |
|---|---|---|
| Clean Link | LinkCleaner | `LinkCleaner.clean` |
| Transform Text (15 transformations: case, Base64, URL, JSON, SHA-256/512) | TextTools | `CaseConversion`, `Base64Codec`, `URLPercentCoding`, `JSONFormatter`, `HashGenerator` |
| Generate Password / Passphrase (saved options) | PasswordGenerator | `PasswordGenerator.password/passphrase` |
| Create QR Code (PNG `IntentFile`) | QRStudio | `QRCodeRenderer.pngData` |
| Remove Photo Location | PhotoPrivacy | `PhotoMetadataStripper.strip(.locationOnly)` |
| Convert or Resize Image | ImageTools | `ImageProcessor.process` |
| Pick Color from Image, Convert Color | ColorTools | `PixelSampler`, `ColorParser`, `ColorDescription` |
| Merge PDFs, Images to PDF | PDFTools | `PDFProcessor.merge/imagesToPDF` |
| Look Up DNS | NetworkTools | `DNSLookup` |
| Compress Video | VideoCompressor | a job: `FileJobStore` + `JobRunner` + `VideoCompressorEngine` |

- `supportedModes = .background` on all (iOS 26, `IntentModes`).
- `CancellableIntent` (iOS 26.4) on Merge PDFs and Images to PDF via
  `@available(iOS 26.4, *)` extensions; `withIntentCancellationHandler`
  cancels the work task, and PDF Tools deletes its staging file.
- Compress Video: `ProgressReportingIntent`; `@available(iOS 27.0, *)
  extension CompressVideoIntent: LongRunningIntent`, and on iOS 27
  `performBackgroundTask` wraps the work. On iOS 26 the same job runs in
  the intent with progress; a very long video can outlast the time the
  system gives an intent (known limitation; it is then a normal job in the
  Jobs tab). Uses the options saved in Video Compressor, with the
  intent's quality.
- `PenknifeIntents` (new target): `IntentEnvironment` task-local
  settings, work folder and job store (so tests inject fakes),
  `IntentFiles.materialize` (copies URL files, writes data files),
  `IntentFiles.file`.
- Password Generator's setting keys moved, with the same names, from the
  `@MainActor` screen to `PasswordGeneratorSettings` so the intent can read
  them; the screen uses them from there.
- App Shortcuts (10): Clean Link, Transform Text, Generate Password, Create
  QR Code, Remove Location, Convert Image, Convert Color, Merge PDFs, Look
  Up DNS, Compress Video; each with two phrases containing
  `\(.applicationName)`, a short title and an SF Symbol. Images to PDF and
  Pick Color from Image are in Shortcuts but not App Shortcuts (limit 10).

### Tests

`perform()` called for each intent with fakes: Clean Link; Transform Text
(7 cases + JSON matches the screen + bad input); Generate Password with a
private settings store (length 32, no symbols) and passphrase (4 words),
key names unchanged; QR PNG decodes back; Remove Location output has no
GPS and the original keeps it; Convert Image 400 × 200 PNG to 100 × 50 JPEG
and empty input; Convert Color and Pick Color; Merge order; Images to PDF
page size; DNS with a fake querier and a refused `.local` host. Compress
Video runs the intent's own work (`prepare()`) with a temporary job
store: `perform()` on iOS 27 wraps it in `performBackgroundTask`, which
needs the App Intents runtime, so it is not called in a unit test.
Device checklist: run each shortcut, the Action button and Siri phrases.

---

## Phase 8: Polish and release readiness

Commit: `chore: polish UI and prepare for release`.

### Built

- "How Penknife Works" (`HowPenknifeWorksView`): share sheet, adding
  Penknife to share-sheet Favourites, Shortcuts/Siri/Action button, the
  Jobs tab. Shown once at first launch (new key `penknife.app.hasSeenIntro`,
  set when the sheet is dismissed) and from Settings.
- Settings: How Penknife Works; Privacy ("Penknife collects no data", what
  stays on the iPhone, no accounts/analytics/ads/tracking, Network Tools
  only contacts the typed host on tap); About (version, build, "free, with
  no in-app purchases"); Acknowledgments (EFF Large Wordlist CC BY 3.0;
  OKLab by Björn Ottosson; CSS Color 4 matrices and gamut mapping).
- UI tests: a `launch()` helper closes the guide if it shows; new test
  opens the guide from Settings.

### String catalogs (decision)

- `Penknife/Localizable.xcstrings` (753 strings) and
  `ShareExtension/Localizable.xcstrings` (693), plus `InfoPlist.xcstrings`
  in both (display name and usage descriptions).
- Package code calls `String(localized:)` and `Text("...")` without a
  bundle, so at run time it looks strings up in the main bundle: the app,
  or the extension. So each catalog holds its own target's strings and
  those of every package it links, which is where a translation must go
  for it to show.
- `xcodebuild` does not sync catalogs (only the Xcode editor does), and
  package targets do not emit `.stringsdata` by default. The catalogs
  were filled with Xcode's own tools, which is how to refresh them after
  string changes:
  1. `xcodebuild -scheme Penknife -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath <dd> SWIFT_EMIT_LOC_STRINGS=YES build`
  2. `xcrun xcstringstool sync Penknife/Localizable.xcstrings --stringsdata <app and package .stringsdata>`
     and the same for `ShareExtension/Localizable.xcstrings` with the
     extension's and packages' files.
- Composed sentences found by the catalog (" HDR is kept.") were rewritten
  as whole sentences. English needs no compiled output (keys are the
  English text), so the archive has no `en.lproj` yet; it appears with the
  first translation.
- Not in a catalog: format names and technical tokens in copied reports
  ("HEX", "RGB", "TLS", "TTL", DNS type names), App Shortcut phrases (an
  `AppShortcuts.xcstrings` is only needed for other languages).

### Accessibility pass (code review of every screen)

Checked: every icon-only control has a label (`CopyButton` icon-only uses
its label; page cells, sampler, progress views, job rows); grouped rows
use `.accessibilityElement(children: .combine)`; value rows switch to a
stacked layout at large sizes (`ViewThatFits`); no fixed-height text; the
photo sampler has an adjustable action and Move Up/Down; page reordering
has a list for VoiceOver; the page-turn animation respects Reduce Motion;
status uses icons as well as color (Pass/Fail, job states). No changes
were needed beyond the new screens.
Remaining (need a device): VoiceOver order on every screen, the largest
accessibility text size on small screens (long HTTP header values, PDF
grid captions), Bold Text, Increase Contrast.

### Light and dark mode

All screens use system colors and materials. The only fixed colors are the
white and black rings over photos in Color Picker (readable on any image in
either mode) and the color swatches and contrast preview, which show the
user's chosen colors by design. Semantic red/green for errors and
Pass/Fail are system colors that adapt.

### Release hygiene (verified)

- MARKETING_VERSION 1.0 and CURRENT_PROJECT_VERSION 1 for every target;
  archive shows 1.0 (1) for app and extension.
- No `print(` in sources; no TODO or FIXME anywhere.
- DEBUG-only preview code is not in the Release binary: `strings` finds
  none of "preview.stripMetadata", "PreviewWordCountEngine",
  "penknife.previews"; a control string ("penknife.app.hasSeenIntro") is
  found.
- Usage descriptions: camera (QR scanning) and add-only photos, specific.
  Notifications need no usage string. No local network, location, contacts
  or tracking keys.
- Privacy manifests: identical in app and extension; `NSPrivacyTracking`
  false, no tracking domains, no collected data, UserDefaults `1C8F.1`
  (App Group). Scan for other required-reason APIs (file timestamps, boot
  time, disk space, active keyboards, `UserDefaults.standard`): none used
  (`WorkDirectory.creationDate(fromName:)` parses Penknife's own folder
  names, not file attributes).
- `xcodebuild ... archive -archivePath /tmp/Penknife.xcarchive
  CODE_SIGNING_ALLOWED=NO`: ARCHIVE SUCCEEDED, no compiler warnings; the
  app has `PrivacyInfo.xcprivacy` and `Metadata.appintents`.
