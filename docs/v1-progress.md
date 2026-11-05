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
| 2 Jobs | done | see Phase 3 entry |
| 3 Color Picker | pending | |
| 4 PDF Tools | pending | |
| 5 Network Tools | pending | |
| 6 Video Compressor | pending | |
| 7 App Intents | pending | |
| 8 Polish | pending | |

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

Commit: `feat(jobs): add background job store, share handoff and Jobs tab`.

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
  `ToolContext.progress` (`ProgressReporter`, clamped 0...1) and is saved in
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

`JobTests` (26 cases with `FakeHeavyEngine`, `Gate`, `TestClock`,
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
