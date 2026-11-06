# Penknife iPhone Duo adaptation: progress log

Branch `v1-completion`, started at a0f378f ("feat(app): add app icon").
Phases run in order; each ends with the full gate green and one commit.
If context is lost, re-read this file and `git log` first.

| Phase | Status | Commit |
|---|---|---|
| 1 String catalogs per module | done | 3e630d8 |
| 2 Resizability audit | done | 4078b88 |
| 3 Adaptive navigation | done | 9bfe279 |
| 4 Toolbars and side bars | done | 7bb9fd3 |
| 5 Side-by-side input and output | done (Text Tools only) | e2457bf |
| Follow-up: tool state across width changes | done | ec5e13d |
| Follow-up: open job across width changes | done | see its section (`fix(jobs)` commit) |

## 0. Preflight and investigation

- Branch `v1-completion`, clean tree, stash "share-extension diagnostics"
  present and untouched.
- `xcodebuild -version`: Xcode 27.2, build 27B52. SDK iPhoneOS27.2.

### iPhone Duo APIs in the SDK (exact declarations)

SwiftUI (`SwiftUI.swiftmodule/arm64e-apple-ios.swiftinterface`):
- `@available(iOS 27.0, macOS 26.1, watchOS 27.0, tvOS 27.0, visionOS 27.0, *) public struct ToolbarItemVisibilityPriority : Hashable, Sendable`
  with `static let automatic`, `low` and `high` (iOS 27.0),
  `init(lowerThan:)` and `init(higherThan:)` (iOS 27.0), `Comparable`
  (anyAppleOS 27.0); `ToolbarContent.visibilityPriority(_:) -> some ToolbarContent`
  and `CustomizableToolbarContent.visibilityPriority(_:)` (iOS 27.0).
- `@available(anyAppleOS 27.1, *) public struct ToolbarVerticalCompressionBehavior : Hashable, Sendable`
  with `static let automatic`, `prefersToolbarItems` and `prefersTabBar`
  (iOS 27.1); `View.toolbarVerticalCompressionBehavior(_:) -> some View`
  (anyAppleOS 27.1).
- `@available(iOS 27.0, visionOS 27.0, *) public struct ToolbarOverflowMenu<Content: View> : ToolbarContent, CustomizableToolbarContent`
  with `init(@ContentBuilder content:)`; `View.toolbarOverflowMenu(content:)`
  (iOS 27.0).
- `TabViewStyle.sidebarAdaptable` (iOS 18, existing).

SwiftUICore (`SwiftUICore.swiftmodule/arm64e-apple-ios.swiftinterface`):
- `@available(anyAppleOS 27.1, *) public struct ReservedRegion : Equatable, Hashable, Identifiable, Sendable`
  with `id`, `kind: ReservedRegion.Kind`, `frame: CGRect`,
  `margins: EdgeInsets`, `isActive: Bool`; `Kind` has `occlusion` and
  `division`; `QueryOptions` has `includeInactive`.
- `GeometryProxy.reservedRegions(kind:options:layoutDirectionBehavior:) -> [ReservedRegion]`
  (anyAppleOS 27.1; options default `[]`, direction default `.mirrors`).
- `@available(anyAppleOS 27.1, *) public struct ArrangementView<Primary: View, Secondary: View> : View`
  with `init(@ContentBuilder primary:, @ContentBuilder secondary:)`;
  `View.arrangementViewStyle(_ style: some ArrangementViewStyle)`;
  `ArrangementViewStyle.split` (`SplitArrangementViewStyle`, with
  `axes(_:)`) and `.overlay` (`OverlayArrangementViewStyle`).

UIKit (`UIKit.swiftmodule`): `UIView.ReservedRegion` (`occlusion`,
`division`, `includeInactive`), `UIView.reservedRegions(kind:options:)`,
`UIArrangementViewController` with `UISplitArrangement` and
`UIOverlayArrangement`; `UIKit/Headers/UIViewReservedRegion.h`.

### Simulators

- Device types include `iPhone Duo` (`com.apple.CoreSimulator.SimDeviceType.iPhone-Duo`).
  Runtimes: iOS 26.5, iOS 27.0, iOS 27.2 (24B8117) and a Duo runtime
  iOS 27.2 (24B91016s, `com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4`).
- Created "Penknife iPhone Duo" on the Duo runtime:
  `802A4D63-25B9-4324-98A3-E79CBE0512DC`. Gate step 3 runs the app tests
  on it.
- iOS 26 floor: iPhone 18 Pro cannot run iOS 26.5 (simctl: "Incompatible
  device"), so the floor build uses the existing iPhone 17 Pro, iOS 26.5.

### What was read

docs/v1-progress.md, RootView, ToolListView, ToolSearchView,
ToolScreenFactory, every tool's screen, model and share screen, the share
extension root, the string catalogs. App Info.plist settings: generated
plist with `UIApplicationSceneManifest_Generation = YES` (SwiftUI scene
lifecycle), `UILaunchScreen_Generation = YES`,
`UISupportedInterfaceOrientations_iPhone` = portrait, landscape left and
right; no `UIRequiresFullScreen`.

### Gate used

1. Package tests (iPhone 18 Pro). 2. App tests (iPhone 18 Pro).
3. App tests on Penknife iPhone Duo. 4. iOS 26 floor build: Penknife,
Debug, `platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5`. 5. Release
builds of Penknife and ShareExtension. 6. No new warnings; diff and
.xcstrings checked. 7. `xcrun simctl shutdown all`.

---

## Phase 1: String catalogs owned by each module

Commit: `fix(l10n): move package strings into per-module string catalogs`, 3e630d8.

### Why Xcode removed the strings

The Xcode editor syncs a catalog only from the `.stringsdata` of the
target that owns it (the same step as `xcstringstool sync <catalog>
--stringsdata <that target's files>`). The v1 app and extension catalogs
held package strings, which never appear in the app's or extension's
`.stringsdata`. Sync treats such keys as gone from source: an extracted
key that is no longer found and has no translation is removed (one that
has translations would be kept and marked stale). So opening the project
deleted the ~1,900 lines of package keys. Reproduced in this run: syncing
the app catalog from the app target's own `.stringsdata` alone takes it
from 753 keys to 99, and the extension's from 693 to 21.

### Fix

- `Package.swift`: `defaultLocalization: "en"`; every package target with
  user-facing text (19: PenknifeCore, PenknifeUI, PenknifeIntents,
  PhotoMetadata and each tool's engine and UI target) has
  `resources: [.process("Localizable.xcstrings")]` and owns that catalog.
  PenknifeTools has no text and no catalog. With a catalog and a default
  localization, Xcode emits `.stringsdata` for the package targets itself,
  so the editor now syncs each module's catalog from its own sources.
- Lookups use the module bundle, as the SDK supports:
  `String(localized:..., bundle: .module)` (Foundation
  `init(localized:table:bundle:locale:comment:)`), `Text(_:bundle: .module)`
  (`Text(_:tableName:bundle:comment:)`), and
  `LocalizedStringResource("...", bundle: .module)` (Foundation
  `LocalizedStringResource.init(_:table:locale:bundle: Bundle, comment:)`)
  passed to SwiftUI's `LocalizedStringResource` initializers (Button,
  Label, Section, Toggle, Picker, LabeledContent, TextField, SecureField,
  ContentUnavailableView, ProgressView, navigationTitle,
  accessibilityLabel/Hint, alert). Tool descriptors' titles and summaries
  carry the module bundle, so the app and extension show them from the
  tool's catalog.
- Every `LocalizedStringKey` in package code (which always resolves in the
  main bundle) became `LocalizedStringResource` created with
  `bundle: .module`, including computed titles such as
  `PasswordStrength.title`. A bare literal converted to
  `LocalizedStringResource` silently uses the main bundle, so all such
  literals were found and wrapped; none remain (checked by search).
- `CopyButton` takes `accessibilityLabel: LocalizedStringResource?` (the
  caller's resource, so the caller's catalog), defaulting to PenknifeUI's
  own "Copy" / "Copy Image".
- JSON syntax error messages (shown to the user, never localized before)
  now use `String(localized:bundle: .module)`.
- App and extension catalogs keep only their own targets' strings (99 and
  21).
- Not changed: App Intents titles, parameter titles, descriptions and enum
  display names stay plain literals. The extracted App Intents metadata
  records only the key (`{"key": "Clean Link"}`), no bundle or table:
  checked by building one intent with `bundle: .module` and reading
  `extract.actionsdata`, which was identical, so the change was reverted.
  Shortcuts resolves those keys itself; the strings are still extracted
  into the module catalogs. Where translated intent strings must live is
  an open question for the first translation (verify in Shortcuts).
- The rewrite was done with a Swift-aware script (string literals with
  interpolation, raw and multi-line strings, nested brackets), 616 sites,
  then by hand for 3 `Text` interpolations inside resources and the key
  types above.

### English unchanged

For the development language Xcode compiles nothing: `xcstringstool
compile --dry-run` on these catalogs lists no outputs (untranslated
source-language entries are not emitted), so the module bundles hold no
`en.lproj`, and every lookup returns the text in the code, exactly as
before. Per-module tests (`StringCatalogTests.swift` in each test target,
helper `CatalogSupport.swift`) read the module's catalog from the
repository and check that production strings, including positional
multi-argument ones such as "Saved %1$lld of %2$lld items. %3$lld could
not be saved.", "\"%1$@\" has no %2$@ records.", "...between 1 and %1$lld
images, but received %2$lld." and "%1$@ to %2$@", equal the catalog's
English with the same arguments, that each sampled key is in the owning
module's catalog, and that the app and extension catalogs no longer hold
package keys. Every module has a test; ColorToolsUI, NetworkToolsUI and
VideoCompressorUI have only catalog checks (their strings are in views).

### Stability (command and result)

Script `sync_catalogs.sh <derivedData>` (kept in the run's scratchpad;
its steps): build the app with all package targets,
`xcodebuild -scheme Penknife -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath <dd> build`,
then for each of the 21 catalogs
`xcrun xcstringstool sync <catalog> --stringsdata <its own target's .stringsdata>`.
After syncing once: a second build plus sync, and a clean build (empty
derived data) plus sync, both left every `.xcstrings` file byte-identical
(compared with `cmp` against a snapshot). `xcodebuild` itself never writes
catalogs; only the editor's sync does, and that sync is now a no-op.

### UI tests on the Duo

The Duo's outer display draws the tab bar as a vertical side bar, exposed
to UI tests as a toolbar, and puts the back button there (identifier
`BackButton`). The UI tests now find tab buttons in the tab bar or the
side bar (`tab(_:in:)`) and go back through the navigation bar or the
side bar (`goBack(from:in:)`). No app code changed for this.

---

## Phase 2: Resizability audit

Commit: `fix(layout): remove fixed sizes and screen assumptions`, 4078b88.

### Findings and fixes

| Finding | Where | Action |
|---|---|---|
| `UIScreen.main` | none in any target | none needed |
| `UIRequiresFullScreen` | not set | none: Split View and resizing allowed |
| Orientation locks | none; iPhone supports portrait and both landscapes | none |
| `GeometryReader` | ColorToolsUI `PixelSamplerView`, measures its own image to place the marker and loupe | correct for any width; no phone-width math |
| QR code `.frame(maxWidth: 280, maxHeight: 280)` | QRStudio `QRCodeImageView` | now `containerRelativeFrame`: 75% of the container's width, at most 40% of its height. On a 402 pt iPhone in portrait this is about 300 pt (was 280); in landscape it stays on screen (smaller than before) |
| PDF page cells `.frame(width: 90, height: 120)` and `GridItem(.adaptive(minimum: 96))` | PDFToolsUI `EditPagesScreen` | flexible cells at a 3:4 page shape; column count from the grid's measured width (`@ScaledMetric` minimum 96 pt, so it grows with text size) |
| Thumbnails and swatches 22 to 56 pt (Photo Privacy and Image Tools rows, color swatches, palette, sampler marker, loupe, reorder list) | various | kept: icon sizes for content, independent of the display; not layout widths |

### Grids

`ReservedRegionLayout.columnCount(width:minimumWidth:spacing:divided:)`:
as many columns as fit; when an active fold (`ReservedRegion.Kind.division`)
crosses the grid, an odd count above one is lowered by one, so columns
split evenly at the fold. Used by the PDF page grid (the only grid). The
saved color palette and the image rows of Image Tools and Photo Privacy
are lists, one row per item at full width, so there are no columns to
divide; they are not changed.

### Keeping clear of the fold

`View.keepsClearOfReservedRegions()` (PenknifeUI): on iOS 27.1 and later,
`onGeometryChange` reads `GeometryProxy.reservedRegions(kind: .division)`
and `(kind: .occlusion)`, keeps the active ones grown by their `margins`,
and pads the content so it sits wholly on the larger side of any region
that crosses it (`ReservedRegionLayout.insets(for:avoiding:)`). On iOS 26,
or with no regions, the view is unchanged. Applied to the QR code image,
and to Color Picker's photo with its marker and loupe (the loupe is drawn
inside the photo's frame, so it moves with it). The PDF thumbnails use the
even column count instead, since a grid should use both halves.

### Scene lifecycle

The app uses the SwiftUI lifecycle (`@main struct PenknifeApp: App` with a
`WindowGroup`; generated scene manifest) and launches on the iPhone Duo
simulator: all app and UI tests pass there (gate step 3).

### Tests

`ReservedRegionLayoutTests` (PhotoPrivacyTests, which links PenknifeUI):
no regions; a vertical fold on either side of centre; a horizontal fold;
regions outside the view; column counts at 402 and 800 pt, divided and
not, and degenerate widths. The reserved regions themselves exist only on
a folding display with iOS 27.1 (manual checklist).

---

## Phase 3: Adaptive navigation

Commit: `feat(layout): show tool list and tool side by side on wide displays`, 9bfe279.

### Layout

- Tools and Search tabs (`AdaptiveToolsTab`): regular width is a
  `NavigationSplitView` whose sidebar is the existing tool list (categories
  as sections; `List(selection:)` with the same `NavigationLink(value:)`
  rows, which select instead of push in a sidebar) and whose detail is the
  selected tool in its own `NavigationStack` (for tools with their own
  screens, such as PDF Tools), or "Choose a Tool" when none is selected.
  Compact width is today's `NavigationStack` with the same list and
  `navigationDestination(for: ToolID.self)`.
- Jobs: regular width is a split view of the job list and the selected
  job's details ("Choose a Job" when none); compact is today's stack. Both
  use `JobsModel.path` (`selectedJob` is its last item), so a job link or a
  width change shows the same job. (Going back to compact closed the job
  until the Jobs follow-up below.)
- Settings unchanged.
- `TabViewStyle.sidebarAdaptable` (decision: not adopted). On regular
  width it turns the tab bar into a sidebar, which would sit next to the
  Tools tab's own split-view sidebar (two sidebars side by side), and on the
  Duo's outer display the system already draws the tab bar as a vertical
  side bar on its own. The four tabs stay as they are on every width.

### State continuity

- `ToolSessionStore` (PenknifeUI): each tab's open tool's model, keyed by
  `ToolID`, held above the container. Tool screens take their model
  through `ToolSessionReader` from `EnvironmentValues.toolSessions`; with
  no store (previews, the share extension, tests) the reader owns one.
- Converted: Photo Privacy, Image Tools, Color Picker and Video
  Compressor (each view is a reader; its old body is a `...Screen` that
  receives the model); PDF Tools (`PDFToolsSession` keeps the open
  operation's `PDFWorkModel`, created only when that screen is built,
  since `NavigationLink` builds destinations eagerly); Text Tools and Link
  Cleaner (`TextToolsDraft`, `LinkCleanerDraft`: typed text, operation,
  result).
- `ToolsNavigation` (app, one per tab, held in `RootView`'s `@State`):
  `selection` is the split view's selection and the stack's one-item path.
  Setting it calls `sessions.retainOnly(selection)`, so choosing another
  tool, or going back to the list, releases the previous tool's model and
  with it its `ScratchDirectory`. A width change never touches the
  selection, so the session survives.
- `SceneStorage` keeps only the selected tool's ID (keys
  `penknife.tools.selectedTool` and `penknife.search.selectedTool`), and
  restores it for tools that still exist. The search text is kept in the
  Search tab's `ToolsNavigation` too.
- QR Studio, Network Tools, the open PDF operation and Edit Pages' unsaved
  edits were not kept across a width change when this phase shipped; the
  follow-up "Tool state across width changes" (below) keeps them. Still
  not kept, by decision: Password Generator's generated value (a new one
  on a width change is acceptable; its options are saved settings and are
  kept), and transient screen state such as an open file picker, an open
  sheet or a Save to Photos message.
- Changed on a normal iPhone: within PDF Tools, going back from an
  operation to the list and opening the same operation again now shows its
  files (before, the files were dropped on going back); opening another
  operation or leaving PDF Tools still releases them. iPhone Pro Max
  models in landscape are regular width, so they now show the split view.

### Tests

- `ToolSessionStoreTests` (ImageToolsTests): a rebuilt screen gets the
  same `ImageToolsModel`, with its imported photo and scratch folder still
  on disk; choosing another tool releases the model (weak reference nil)
  and deletes its scratch folder; `retainOnly` keeps only the selected
  tool.
- `thePDFSessionKeepsTheOpenOperationsFiles` (PDFToolsTests): same model
  for the same operation; opening another releases it.
- `ToolsNavigationTests` (app): stack path and sidebar share one
  selection; leaving a tool releases its session while a width change does
  not; saved IDs restore only for known tools.
- UI test `testSplitLayoutOpensAToolBesideTheList`: rotates to landscape
  and, at regular width, opens Link Cleaner in the detail with the list
  still visible. It passed on iPhone 18 Pro Max (regular width in
  landscape); it skips on iPhone 18 Pro and on the Duo's outer display,
  which stay compact in landscape. `simctl` has no fold control, so the
  inner display is on the manual checklist.

---

## Phase 4: Toolbars and side bars

Commit: `feat(layout): adapt toolbars for vertical bars on iPhone Duo`, 7bb9fd3.

### Inventory and changes

- Toolbar items before: Done (confirmation) on every share screen, the
  guide and the handoff screen; Cancel on the share root and the QR
  camera; bottom-bar primary actions on the share screens (Copy and Done,
  Copy Image and Done, Share Clean Copies, Share, Save to Files), already
  Labels with SF Symbols; "Clear All" text buttons on the Photo Privacy and
  Image Tools screens. No custom ellipsis menus anywhere.
- "Clear All" is now `Button(_:systemImage: "trash", role: .destructive)`,
  a Label with title and symbol. Done and Cancel stay text, as their
  meaning needs. Copy and Share were already Labels with
  `doc.on.doc`/`square.and.arrow.up`.
- Image Tools' share screen: Share and Save to Files are one
  `ToolbarItemGroup(placement: .bottomBar)`; no manual spacers anywhere.
- Visibility priority (`ToolbarItemVisibilityPriority`, iOS 27):
  `View.toolbar(overflowing:_:)` (PenknifeUI) adds toolbar items with
  `.high` (primary: Done, Copy and Done, Share, Save; they overflow last)
  or `.low` (Clear All; it overflows first). On iOS 26 the items are added
  unchanged. The system overflow menu is used; nothing custom.
- Vertical compression (`ToolbarVerticalCompressionBehavior`, iOS 27.1):
  every tool screen, through `ToolScreenFactory.screen(for:)`, uses
  `.prefersToolbarItems` (decision): tool screens are tasks, so on short
  bars the tab bar compresses and the tool's own items stay. The share
  extension has no tab bar, so it is not applied there.

### Release link problem (and fix)

The first version used `if #available(iOS 27.0, *)` inside a
`@ToolbarContentBuilder`. Debug built, but the Release link of the share
extension failed: `Undefined symbols ... opaque type descriptor for
<<opaque return type of static SwiftUI.ToolbarContentBuilder.buildLimitedAvailability(SwiftUI.ToolbarContent) -> some>>`.
The availability check now happens in a view builder
(`PrioritizedToolbar`), which applies `.visibilityPriority` to the whole
toolbar inside the guarded branch, so the toolbar builder never needs
limited availability. Both Release builds link with no warnings.

### Share extension on the outer display

The share screens keep Done in `.confirmationAction`, Cancel in
`.cancellationAction` and the primary action in `.bottomBar`, all standard
placements the system moves into side bars. The primary action and Done
now have the high priority, so they are the last to overflow. The share
sheet cannot be driven by UI tests, so its side-bar layout is on the
manual checklist.

### Tests

Toolbar priority and bar placement cannot be checked in a unit test. The
Duo UI tests (gate step 3) exercise the side bar: tab buttons and the
system back button are found there. Manual checklist items cover overflow
order on the outer display.

---

## Phase 5: Input beside output on wide displays

Commit: `feat(layout): split input and output on wide displays`, e2457bf.

### API

`ArrangementView(primary:secondary:)` with `.arrangementViewStyle(.split)`
(SwiftUICore, `@available(anyAppleOS 27.1, *)`; declarations quoted in
Phase 0). It is used inside the tool screen, which already sits in the
navigation container's detail; it never wraps a `NavigationStack` or
`NavigationSplitView`.

### Text Tools: adopted

- `TextToolsScreen` builds two section groups, `inputSections` (text
  field, transformation picker, options) and `resultSections` (result,
  counts, copy and share). On regular width and iOS 27.1 or later they are
  two Forms in an `ArrangementView`, split style: input as primary, result
  as secondary. The result column shows "The result appears here as you
  type." while the input is empty, so it is never a blank column.
- iOS 26, or compact width (every normal iPhone in portrait, the Duo's
  outer display): one Form with the same sections in the same order as
  before. The draft, its `onChange` and its `task` are unchanged, and the
  draft comes from the tool session, so a width change keeps the text.
- Why it helps: the result updates on every keystroke. Side by side, the
  user types and watches the result without scrolling, and long results
  no longer push the input off screen.

### Skipped, and why

- Link Cleaner: the input is one link field and the output is one link
  plus its removed parameters. Side by side, each column is half as wide,
  so long tracking links wrap into more lines; the whole screen already
  fits on a wide display without scrolling. No clear gain.
- Color Picker contrast checker: it is already result first (preview,
  ratio and WCAG levels at the top, the two colors under them), so the
  output stays in view while the colors change. Splitting would separate
  the preview from the color fields it reflects and double the scrolling
  of the color sections. No clear gain.

### Tests

- UI test `testTextToolsShowsInputBesideResultOnRegularWidth`: rotates to
  landscape and, at regular width, opens Text Tools and finds the result
  column's hint. It passed on iPhone 18 Pro Max (iOS 27.2); it skips on
  iPhone 18 Pro and on the Duo's outer display (compact in landscape).
  A one-off probe on Pro Max, run before the test was written and not
  kept, confirmed the split was active.
- The Text Tools catalog gained one key, "The result appears here as you
  type."; `textToolsStringsComeFromItsCatalog` now checks it is there.

---

## Final report

All five phases are done, each committed on `v1-completion` after the
full gate passed (package tests and app tests on iPhone 18 Pro, app tests
on the Penknife iPhone Duo simulator, the iOS 26.5 floor build, Release
builds of Penknife and ShareExtension for `generic/platform=iOS`, no new
warnings, only the phase's files in the diff, `xcrun simctl shutdown all`).
Nothing was pushed; `main` and the stash were not touched; no
entitlements, privacy manifests, signing, bundle IDs, AppIcon or
SettingKey names changed; engines and their outputs, share item
classification and the activation rule are unchanged.

### Per phase

| Phase | Status | Commit | Changes | Tests | Skipped, and why |
|---|---|---|---|---|---|
| 1 String catalogs per module | done | 3e630d8 | `defaultLocalization: "en"` and a catalog for each of 19 package targets; lookups through `bundle: .module`; `LocalizedStringKey` replaced by `LocalizedStringResource` in package code; app and extension catalogs keep only their own strings (99 and 21) | a `StringCatalogTests` per module (English text equals the catalog's, keys in the owning catalog, none left in app or extension); UI test helpers for the Duo side bar | App Intents strings stay plain literals: their metadata stores only the key, so `bundle:` has no effect (checked) |
| 2 Resizability audit | done | 4078b88 | QR code sized with `containerRelativeFrame`; PDF page grid with computed columns and 3:4 cells; `keepsClearOfReservedRegions()` on the QR code and the Color Picker photo | `ReservedRegionLayoutTests` | Content thumbnails and swatches (22 to 56 pt) kept: icon sizes, not layout widths |
| 3 Adaptive navigation | done | 9bfe279 | `NavigationSplitView` on regular width for Tools, Search and Jobs; `ToolSessionStore` keeps the open tool's model across the stack/split switch; SceneStorage keeps only the tool ID | `ToolSessionStoreTests`, PDF session test, `ToolsNavigationTests`, split-layout UI test (passes on Pro Max, skips where landscape is compact) | `sidebarAdaptable` not adopted (two sidebars side by side); QR Studio, Network Tools, the open PDF operation screen and Edit Pages' unsaved edits reset on a width change (fixed in the follow-up below); Password Generator's value still does, by decision |
| 4 Toolbars and side bars | done | 7bb9fd3 | `.visibilityPriority` (high for primary and Done, low for Clear All) through `toolbar(overflowing:_:)`; Clear All as a Label with `trash`; Image Tools share actions in one `ToolbarItemGroup`; `.prefersToolbarItems` on tool screens | Duo UI tests drive the side bar (tabs, back button) | `ToolbarOverflowMenu` not used: the system overflow menu is enough, and there is no custom menu to move into it |
| 5 Input beside output | done (Text Tools only) | e2457bf | Text Tools shows input and result in an `ArrangementView` (split) on regular width with iOS 27.1; one column otherwise | `testTextToolsShowsInputBesideResultOnRegularWidth` (passes on Pro Max, skips where landscape is compact); catalog test checks the new hint | Link Cleaner (one link in, one link out; half-width columns wrap long links more) and the contrast checker (already result first; a split would separate the preview from its colors) |

### SDK citations for every Duo API used

All from the iOS 27.2 SDK in Xcode 27.2 (27B52), read from the module
interfaces; each use has an iOS 26 path that keeps the old behavior.

| API | Declaration | Availability | Used in | iOS 26 path |
|---|---|---|---|---|
| `ToolbarItemVisibilityPriority` (`.high`, `.low`) and `ToolbarContent.visibilityPriority(_:)` | SwiftUI.swiftinterface: `public struct ToolbarItemVisibilityPriority : Hashable, Sendable`; `func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some ToolbarContent` | iOS 27.0 | PenknifeUI `ToolbarAdaptation.swift` (`PrioritizedToolbar`) | items added without a priority |
| `ToolbarVerticalCompressionBehavior.prefersToolbarItems` and `View.toolbarVerticalCompressionBehavior(_:)` | SwiftUI.swiftinterface: `public struct ToolbarVerticalCompressionBehavior : Hashable, Sendable` | anyAppleOS 27.1 | PenknifeUI `prefersToolbarItemsOverTabBar()`, applied in `ToolScreenFactory.screen(for:)` | no modifier |
| `ReservedRegion` (`kind` `.division`/`.occlusion`, `frame`, `margins`, `isActive`) and `GeometryProxy.reservedRegions(kind:options:layoutDirectionBehavior:)` | SwiftUICore.swiftinterface: `public struct ReservedRegion : Equatable, Hashable, Identifiable, Sendable` | anyAppleOS 27.1 | PenknifeUI `ReservedRegionLayout.swift` (`keepsClearOfReservedRegions()`, `isDividedByFold(_:)`); QR code, Color Picker photo, PDF page grid | no padding; column count unchanged |
| `ArrangementView(primary:secondary:)` and `.arrangementViewStyle(.split)` | SwiftUICore.swiftinterface: `public struct ArrangementView<Primary: View, Secondary: View> : View`; `SplitArrangementViewStyle` | anyAppleOS 27.1 | TextTools `TextToolsScreen` | one Form, as before |

Standard APIs that Phase 3 relies on, from before iOS 26:
`NavigationSplitView` (iOS 16), `SceneStorage` (iOS 14) and
`horizontalSizeClass` (iOS 13). Not used: `ToolbarOverflowMenu`,
`TabViewStyle.sidebarAdaptable`, the UIKit equivalents
(`UIView.ReservedRegion`, `UIArrangementViewController`). No private API.

### Manual Device Hub checklist

`simctl` cannot fold the Duo or open the share sheet from UI tests, so
these need the device or Device Hub. For each item, expect standard
system bars, nothing clipped, and nothing under the fold.

- [ ] Outer display, portrait: four tabs in the bar; open each tool; the
  back button and toolbar items are reachable; Clear All overflows before
  Done or Share when space runs out.
- [ ] Outer display, landscape: the tab bar is a vertical side bar; tool
  screens keep their own toolbar items (tab bar compresses first); the
  layout stays single column.
- [ ] Inner display, portrait: Tools, Search and Jobs show list and detail
  side by side; "Choose a Tool" / "Choose a Job" when nothing is selected.
- [ ] Inner display, landscape: same split; Text Tools shows input beside
  result; the PDF page grid has an even column count, split at the fold.
- [ ] Partially folded (book): the QR code and the Color Picker photo sit
  wholly on one side of the fold; no control under it.
- [ ] Split View with another app: Penknife falls back to the single
  column at compact width and back to the split when widened; the open
  tool and its content are kept.
- [ ] Fold or unfold mid-task in Photo Privacy: chosen photos, options and
  cleaned copies are still there.
- [ ] Fold or unfold mid-task in PDF Tools: the open operation screen is
  shown again (about half a second after the change), with its imported
  PDFs, options, results and, in Edit Pages, the unsaved page edits.
- [ ] Share sheet on the outer display: the extension's Cancel, Done and
  primary action are in the side bar and reachable; Copy, Share and Save
  work.
- [ ] VoiceOver with side bars: order goes tab or side bar, navigation
  title, content, then toolbar items; Clear All reads "Clear All"; the
  split's sidebar is read before the detail.

### Limitations and follow-ups

- Password Generator makes a new value on a width change (accepted);
  transient sheets and pickers close.
- Reserved regions, fold behavior and side-bar overflow order are checked
  only by the manual list; the simulator has no fold control.
- Where translated App Intents strings must live is open until the first
  translation (Phase 1).
- iPhone Pro Max models in landscape are regular width, so they now show
  the split layouts (stated in Phase 3).

---

## Follow-up: tool state across width changes

Commit: `fix(layout): keep tool state when the display width changes`.
Removes the Phase 3 limitation for QR Studio, Network Tools, the open PDF
operation and Edit Pages.

### What is kept, and where

All of it lives in the tool's session in the per-tab `ToolSessionStore`
from 9bfe279, so a width change keeps it and leaving the tool (choosing
another tool or going back to the list, `retainOnly`) releases it.
`SceneStorage` still holds only the selected tool's ID.

- QR Studio: `QRStudioDraft` holds the mode, the payload type, every
  field of every type (link, text, Wi-Fi name, password, security and
  hidden flag, the four contact fields), the error correction level and
  the scan results. `QRStudioView` is a `ToolSessionReader` around
  `QRStudioScreen(draft:)`. The Wi-Fi password is still never saved; it
  is in memory only while QR Studio is open. Not kept: the photo being
  read, the camera sheet and a link waiting for confirmation.
- Network Tools: `NetworkToolsSession` holds the open check and one draft
  per check (`HTTPInspectorDraft`, `DNSLookupDraft`, `TCPLatencyDraft`,
  `NetworkStatusDraft`): the address or host, the record types, the
  port, and the check's `NetworkRun` with its last result or error. A
  check still running when the width changes is cancelled
  (`NetworkRun.interrupt()`), its input is kept, and it shows "Stopped
  because the screen size changed. Start the check again to see its
  result." The share sheet owns its own drafts.
- PDF Tools: `PDFToolsSession` holds the open operation and, as before,
  that operation's `PDFWorkModel` (files, results, scratch folder). The
  model now also holds Compress PDF's choice and job state
  (`compression`: flatten pages, the hand-off outcome and error) and Edit
  Pages' `PageEditorModel` (`pageEditor`: page order, deletions, turns,
  selection). PDF to Images and Images to PDF options were already saved
  settings and are read back. `PageEditorModel.load` keeps the edits for
  the same source and only renders thumbnails a cancelled load missed.
- Password Generator: unchanged, by decision; a new value on a width
  change is acceptable.

### Why the open screen needed more than the store

Logging the bindings on iPhone 18 Pro Max (rotation changes its width
class) showed three things, which is also why the Phase 3 UI test, which
only went from compact to regular, passed:

1. The container being torn down writes "nothing open" to the bindings
   it was given: its stack path (`[]`), its sidebar selection, its
   `navigationDestination(item:)` (`nil`), 80 to 170 ms after the size
   class changes. Going back to compact therefore closed the tool too.
2. A stack built during the size transition with its destination already
   set does not push it; it clears it.
3. A push made while the transition is still running is dropped and
   cleared the same way.

Fixes:

- The container guard (since the Jobs follow-up, in
  `NavigationContainerSwitch`, PenknifeUI; the store exposes it as
  `ToolSessionStore.containers`): the tab records which container it builds (`.stack` or
  `.split`, `ToolContainer`) before building it and gives each container
  its kind through `EnvironmentValues.toolContainer`. Navigation bindings
  are wrapped so writes from a container that is no longer active are
  dropped. Used for the app's stack path and sidebar selection and for
  the tools' open screens. Outside the app's tabs (share sheet, previews)
  nothing is wrapped.
- A stack that replaces the split view starts empty
  (`NavigationContainerSwitch.holdsStack`) and pushes the open tool after
  `NavigationContainerSwitch.restoreDelay` (500 ms); the PDF and Network Tools
  lists keep a local `shown` value that starts empty and is set from the
  session after the same delay. Each push then happens like a tap, after
  the transition. The open sub-screen therefore appears about half a
  second after the change, with its state.
- The sub-screen rows can no longer be `NavigationLink`s with a
  destination closure (that push state is lost with the stack) or
  `NavigationLink(value:)` (the app's compact stack has a typed path of
  tool IDs), so they are `SessionNavigationRow` (PenknifeUI): a `Button`
  that sets the session, styled like a link (primary title, tinted icon,
  trailing `chevron.forward`, hidden from VoiceOver). Behavior on a
  normal iPhone is otherwise unchanged: going back to the list closes the
  screen, the PDF operation's files stay until another operation is
  opened.
- `ToolSessionStore.containerDidChange()`, called by the tab when the
  size class changes, reaches sessions that adopt
  `ToolSessionWidthObserver`; Network Tools uses it to stop running
  checks.

### Tests

- Unit, per screen: change the width (`containerDidChange()`, then the
  rebuilt screen's `session(for:)`), expect the same instance and the
  same state; leave the tool (`retainOnly`), expect it released.
  `QRStudioSessionTests` (all fields, payload type, scan results),
  `NetworkToolsSessionTests` (open check, hosts, types, port, last
  result; a running check is stopped with its input kept and its late
  result never shown), `PDFToolsSessionTests` (open operation, Compress
  choice; Edit Pages' order, deletions and turns survive a reload of the
  same PDF; leaving releases session, model and editor and deletes the
  scratch folder).
- App: `ToolsNavigationTests` checks that writes from a replaced
  container are dropped and that a held stack keeps the tool until
  released.
- UI, on iPhone 18 Pro Max (portrait compact, landscape regular): PDF
  Tools > Compress PDF with Flatten on, Network Tools > DNS Lookup with a
  host typed, and QR Studio with Text and a value typed; each rotates to
  landscape and back and expects the same screen and value both ways.
  They skip on iPhone 18 Pro and the Duo's outer display, where landscape
  stays compact. The fold itself stays on the manual checklist.
- String catalogs: one new key in NetworkToolsUI, checked by its catalog
  test.

---

## Follow-up: open job across width changes

Commit: `fix(jobs): keep the open job when the display width changes`.

### Reproduced first

`testOpenJobSurvivesAWidthChange` (UI, iPhone 18 Pro Max) opens a job
through its `penknife://job/<id>` link, as a job notification does, then
rotates to landscape and back. No UI test can make a real job (the share
sheet cannot be driven, and the app has no test hook to seed the store),
so the link names an ID with no job and the detail shows "Job Not Found";
the navigation is the same as for a real job. Before the fix, compact to
regular kept the detail, and regular back to compact closed it ("Job was
closed by the switch to compact width"), the same as the Tools tab before
ec5e13d.

### Fix

The Tools tab's guard and held stack were split between
`ToolSessionStore` (`activeContainer`, `guarding(_:in:)`,
`restoreDelay`) and `ToolsNavigation` (`holdsPath`, `releasePath()`), so
they were not reusable as is. They are now one type,
`NavigationContainerSwitch` (PenknifeUI), with the same behavior:

- `show(_:)`, called in the tab's body before it builds the container,
  records the active container and holds the stack when a stack replaces
  the split view.
- `guarding(_:in:)` drops writes from the container that is no longer
  active.
- `holdsStack` (observed) makes the stack path read empty and ignore its
  own writes until `releaseWhenSettled()`, run from `.task(id:)` on the
  width class, releases it after `restoreDelay` (500 ms).

The Tools and Search tabs use it through `ToolSessionStore.containers`;
`ToolsNavigation.path` and `AdaptiveToolsTab` call it instead of their
own copies, and the PDF and Network Tools lists use
`containers.guarding` and `NavigationContainerSwitch.restoreDelay`.
Behavior there is unchanged; the existing tests cover it.

The Jobs tab: `JobsModel.containers` is its switch, and
`JobsModel.stackPath` is `path` as the stack sees it (empty while held).
The sidebar selection and the stack path are guarded, so the open job's
ID in `JobsModel.path` survives the switch; a stack that replaces the
split view pushes the job again about half a second later. Going back
still clears the path. The job store and the runner are unchanged.

### Tests

- UI: `testOpenJobSurvivesAWidthChange`, passes both ways on iPhone 18
  Pro Max; skips on iPhone 18 Pro and the Duo's outer display.
- Unit: `JobsModelTests.theOpenJobSurvivesAContainerSwitchAndClosesOnBack`
  (the split view's stale selection and the held stack's writes keep the
  job; after release the stack shows it; going back clears it).
  `ToolsNavigationTests` now drive the switch through `show(_:)` and
  `release()`.
