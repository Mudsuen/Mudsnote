# Mudsnote Changelog

This file tracks user-visible iterations for the current prototype.
For each iteration, keep three parts:

- Problem
- Fix
- Lesson

Known open issue:

- Window live-resize still shows a dark trailing shadow/transition on some systems even after switching away from the default window shadow path. This is likely tied to macOS compositing for transparent borderless resizable panels and may require a more drastic rendering fallback during resize.

## 2027-01-03 — v1.3.10 macOS minimalist UI, surface token & copy refinement

- Problem — macOS inline tag/mention popovers, Preferences rows, Floating Note Browser empty states, and Editor status labels carried redundant instructional or static copy; non-floating segmented switchers (`OverviewModeSwitcher`, `LibraryViewModeSwitcher`) and pill buttons (`ModernPillButton` / `FocusAwareAccentButton`) drew borders or drop shadows; `LinkEditorSheetController` inputs and `OverviewOutlineEmptyCellView` buttons added resting strokes inside bordered or quiet surfaces; `SuggestionPopoverController` used row selection strokes and hardcoded `calibratedWhite` literals; and `OverviewMetrics.surface2` (`0x181818`) drifted from `LibraryNotesPalette.sidebarBackground` (`0x111111`) alongside hardcoded amber drag-preview colors.
- Fix — Trimmed redundant subtitles and empty-state/status copy across inline suggestions, Preferences (tightening risk/privacy help lines with full details in `toolTip`), Floating Note Browser (`无匹配笔记` only on unmatched search), and Editor windows (quiet default `statusLabel`); flattened `OverviewModeSwitcher` and `LibraryViewModeSwitcher` to borderless, shadowless `surface2` tracks with `raisedSurface` thumbs; removed drop shadows on `ModernPillButton` and aligned `FocusAwareAccentButton` to the MudsUI inverted ink slab (`rootFill`/`rootText`); made `LinkEditorSheetController` inputs recessed `surface2` with focus-only `edgeStrong` borders and `OverviewOutlineEmptyCellView` add buttons borderless `hoverFill` washes; migrated `SuggestionPopoverController` and drag-preview cards to `OverviewMetrics` tokens without selected-row strokes; and unified single-source 4-level surface tokens in `LibraryNotesPalette`/`OverviewMetrics`.
- Lesson — Deriving all four surface tiers and floating/recessed chrome tokens from one adaptive palette eliminates Light/Dark drift and removes redundant strokes and shadows that compete with content.

## 2027-01-02 — v1.3.9 macOS search focus & sheet dismissal alignment

- Problem — Toolbar, Quick Search, waterfall inline search, and link-editor fields retained exterior blue focus rings or active borders when windows lost focus, and clicking outside macOS sheets (`LinkEditorSheetController`, `OverviewNotePickerController`) did not dismiss them.
- Fix — Switched `LibrarySearchField` and `LinkEditorSheetController` inputs to `focusRingType = .none`, gated neutral focus borders on `window?.isKeyWindow == true`, added IME-safe outside-click and deactivation blur scoped to search fields (leaving rich-editor formatting toolbars untouched), reused `LibrarySearchField` in `OverviewNotePickerController`, and installed `SheetOutsideClickDismissMonitor` on both native macOS sheets (top-most sheet only, swallowing the click with no beep or click-through).
- Lesson — Scope outside-click blur away from main document editors whose formatting toolbars depend on keeping `editorTextView` active.

## 2026-12-31 — v1.3.8 macOS inline card editing

- Problem — Double-clicking a note card left the stream and opened a separate reading view.
- Fix — Expand the card in place with the existing rich editor. Save on Done, Escape or an outside click. Keep the open button and Return for full-page editing.
- Lesson — Keep the editor independent of recycled collection items and defer reordering while autosave is active.

## 2026-12-31 — v1.3.7 macOS note stream responsiveness

- Problem — Selecting a card scanned the whole list and loaded a hidden editor. Filtering rebuilt classifications and repeated text layout.
- Fix — Highlight cards on press, index selection by path and open the editor only on navigation. Reuse classification and layout, measure changed cards in batches and keep pinned-file checks out of scrolling.
- Lesson — Verify pointer feedback and editor navigation independently, including selection persistence across thumbnail refreshes.

## 2026-12-31 — v1.3.6 macOS outline hover and branch copy

- Problem — Row-wide hover fills and distant action buttons competed with the outline text.
- Fix — Show a left menu and a disclosure triangle for branches, emphasize the hovered subtree guide and reclaim the right margin. Copy a full topic outline as Markdown from the menu.
- Lesson — Keep hover controls in the indentation gutter and verify that they never shift the editor.

## 2026-12-31 — v1.3.5 macOS outline and mind map

- Problem — Branch colors, persistent counts and repeated node boxes competed with topic titles.
- Fix — Use neutral outline dots with 28-point indentation and move folded counts into tooltips. Draw a high-contrast map root, lightly filled main branches and underlined descendants connected by rounded gray lines.
- Lesson — Use the same anchor for subtree placement, edges and controls when the connection moves below the text.

## 2026-12-31 — v1.3.4 macOS overview outline

- Problem — Repeated arrows and halos made nested topics hard to scan.
- Fix — Show arrows on hover or with VoiceOver, reserve halos for folded topics and tighten indentation.
- Lesson — Keep the arrow and topic dot as separate targets so folding and focusing stay independent.

## 2026-12-31 — v1.3.3 macOS inline editing and shared overview

- Problem — Editing drew a second box beyond the topic. Overview links and topics stayed local even when both Macs shared the same notes.
- Fix — Edit in the original text bounds, resize the node with the draft and label linked-note counts. Enrolled Macs exchange vault-relative overview snapshots in the shared vault. Keep external cards local and back up the previous view before import.
- Lesson — Verify the library and its organization separately. Concurrent offline edits use the newest whole snapshot, with a device ID tie-breaker.

## 2026-12-30 — v1.3.2 macOS search selection and input

- Problem — The footer could consume the entire result area. A changed query could leave the earlier selection offscreen, and clearing the field could open a previous match.
- Fix — Let results fill the panel down to its minimum size on a theme-aware background. Reveal the first match for a new query and preserve selection on refresh. Keep Command-F in the active search panel. Ignore stale actions and leave marked text to the input method.
- Lesson — Test row visibility as well as selection, and exercise the native clear action independently of editing notifications.

## 2026-12-20 — v1.3.1: macOS flomo card visual spacing, focus ring, and metadata rhythm polish

- Problem — Visual inspection of Light & Dark screenshots of the new macOS single-column flomo stream (`LibraryGalleryItem`) revealed excess vertical bottom padding (~12–16pt) inside multi-line preview cards due to overestimated natural line heights in `preferredHeight`, an overly stark 2pt pure black/white selection border, and uneven spacing around the leading `·` metadata separator.
- Fix — Added airy `2.5pt` body line spacing on `previewTextLabel`, calibrated `LibraryGalleryItem.preferredHeight` to match actual rendered header/title/body line metrics for balanced top/bottom padding, softened the selected card border to a refined `1.5pt` monochrome MudsUI focus ring (`primaryText` at 42% light / 56% dark), normalized header metadata separator spacing (`6pt` stack spacing + single-space `·`), and added an env-gated (`MNOTE_RENDER_SNAPSHOTS`) visual snapshot test for Light/Dark verification.
- Lesson — Rendering offscreen Light & Dark Retina snapshots catches subtle optical spacing, focus-weight, and typography rhythm discrepancies that layout unit assertions alone miss.

## 2026-12-20 — v1.3.0: macOS single-column flomo second screen, non-duplicated title/body, and XMind/Mubu MindMap & Outline polish

- Problem — Mnote macOS's second screen (`笔记`) squeezed cards into a 2–5 column masonry grid that hurt scanability; single-phrase Quick Captures and headingless notes whose content matched the title synthesized duplicate `# Title\n\nTitle` bodies and repeated the same text twice in cards and lists; and MindMap/Outline interactions lacked mature XMind/Mubu keyboard ergonomics (`Space`/`F2` edit vs `Space`+drag pan, `Return` commit vs sibling creation, `Shift+Return` newline, `/` and `⌘.` fold, `⌘↑`/`⌘↓` & `⌥↑`/`⌥↓` sibling reorder, same-side vertical navigation, smooth minimal-pan viewport auto-follow, and MindMap drag-and-drop sibling insertion bars).
- Fix — Redesigned `LibraryWaterfallLayout` and `LibraryGalleryItem` into a centered single-column flomo-style card stream (`1` card per row, `680pt` reading measure, top timestamp/pin/tag metadata row, monochrome MudsUI paper cards, aligned header/category bar, and deterministic `↑`/`↓`/`Return`/`Esc` keyboard navigation); added `MarkdownEditorDocument.isBodyRedundantWithTitle`, `nonRedundantPreview`, and `firstPreviewLine(in:excludingTitle:)` across `QuickCaptureDocumentState`, `NoteStore`, and list/card previews so matching title/body never auto-generates or renders duplicate text; and upgraded `OverviewMindMapView` and `LibraryOverviewView` with `Space`+drag hand panning vs `Space`/`F2` inline edit, MindMap `Return` commit-then-sibling vs Outline rapid sibling creation, `Shift+Return` multiline editing, `/` and `⌘.` branch folding, `⌘↑`/`⌘↓` & `⌥↑`/`⌥↓` sibling reordering with context-menu parity and atomic Undo, same-side vertical MindMap arrow navigation, minimal-pan `ensureNodeVisible`, and MindMap drag-and-drop `.before`/`.after`/`.onto` placement with live insertion indicators.
- Lesson — Matching macOS second-screen card ergonomics with iOS's single-column flomo flow, deduplicating title-only notes at the core document contract, and refining MindMap/Outline interactions to XMind/Mubu muscle memory makes browsing, capturing, and structuring notes feel immediately calm and intuitive.

## 2026-12-20 — v1.2.6: macOS & iOS data-safety, sync parity, MudsUI craft, and ergonomics polish

- Problem — On macOS, tag renames/deletes could leave the open editor dirty and trigger false conflict copies, `EditorWindowController` fell back to live disk contents when `sourceContentsAtLoad` was nil, trash mutations skipped `noteMutationLock`/`NSFileCoordinator`, sidebar theme icons lost contrast in Dark Mode (including invisible `.black` and stale cached `.cgColor`), several chrome/editor controls darkened on press or drifted off-center on scale, the selection toolbar could clip off the bottom edge, attachment decode failures looked identical to pending loads, and residual `Mudsnote` display copy remained. On iOS, moving notes across folder depths did not rewrite relative attachment links, `preparePendingWrite` diverged from direct capture (vault-root attachment paths and inline `#tags` instead of YAML frontmatter), `loadPinnedPaths` ignored newer macOS `VaultMetadataManifest` pins once `pins.json` existed, `MarkdownTitleBodyProjection` trimmed trailing Returns and unmounted the Title field when cleared, `.markdown` files were filtered out across the store, exclude-only tag filters hid untagged notes, rapid card checklist taps could race `.changedExternally`, the rich editor mangled image embeds and fenced code blocks while wiping undo on checklist tap, short 1–2 character CJK queries bypassed SQLite FTS5, and low-contrast `#D7BD68` folder yellow / undersized touch targets reduced legibility and ergonomics.
- Fix — On macOS, added coordinated locking around trash mutations, synced open editor buffers and tag bars cleanly after library tag renames/deletes without marking dirty, hardened `EditorWindowController` conflict detection, migrated all 8 theme colors and sidebar/tab/link/note-list/editor surfaces to adaptive Light/Dark APCA tokens (`effectiveAppearance`-safe `cgColor`, centered Reduce-Motion-aware press scaling, non-dimming chrome controls), flipped bottom-edge selection toolbars above the selection, added explicit failed-image placeholders and tabular digits across counters, wired Waterfall search keyboard handoff and Search window Return navigation, and aligned display copy to `Mnote`. On iOS, extended `MarkdownNoteLink.rewritingLinks` to relocate `Attachments/...` links across folder depths, unified `preparePendingWrite` with direct capture (note-relative attachments, YAML frontmatter tags, coordinated writes), reconciled `pins.json` with newer `VaultMetadataManifest` pins while preserving macOS folder order/icons via `merged(with:)`, made `MarkdownTitleBodyProjection` preserve trailing newlines and the active title field, enabled `.markdown` extension parity across store and links, fixed exclude-only tag filters for untagged notes, serialized per-path card checklist toggles, masked fenced code blocks and image embeds in `MarkdownEditorPresentation` while supporting `*`/`+` checklists and undo-safe replacements, enabled 1–2 char CJK FTS5 queries with deleted-path pruning and locked date formatters, upgraded `folderYellow` to adaptive AA contrast (`#9A6300`/`#E5BF52`), gated button press animations on `accessibilityReduceMotion`, raised key interactive touch targets to `>= 44pt`, and tightened Settings/Onboarding/Tag helper copy with matching `zh-Hans` localization.
- Lesson — Keeping macOS and iOS aligned on shared `MudsnoteSharedCore` contracts (`MarkdownAttachmentContract`, `MarkdownTagContract`, `MarkdownConflictContract`, `VaultMetadataManifest`) and gating appearance-sensitive layers, undo stacks, and touch targets with regression tests prevents cross-platform drift and subtle visual/data regressions.

## 2026-12-20 — v1.2.5 macOS checklist search

- Problem — Open Markdown tasks were hard to find across notes. Searching titles or tags also scanned full bodies to generate previews.
- Fix — Add the 有待办 filter to search with or without a keyword. Exclude completed items and fenced examples. Reuse indexed previews for title and tag matches.
- Lesson — Keep checklist discovery read-only and scoped to the selected libraries.

## 2026-12-14 — v1.2.4: macOS Overview hides deleted/missing notes across MindMap, Outline, and Quick Find

- Problem: Notes deleted from the library, Trash, or external editors/iCloud stayed visible in macOS Overview MindMap and Outline as warning-flagged `缺失` cards, inflating topic/note counts and Quick Find matches; in addition, `cachedFileExistenceByPath` was never invalidated on library deletions and in-flight full snapshot reloads could resurrect deleted notes after Trash navigation.
- Fix: Excluded `missingCardIDs` from `OverviewTree` in `OverviewModel.swift` so missing/deleted cards never render in MindMap, Outline, stats, Quick Find, or empty `未归属` buckets while preserving `Overview-v1.json` non-destructively (so notes restored from Trash reappear under their original topic); kept empty-vault detection active when a configured library root exists, respected `pendingDeletionPaths`, invalidated file-existence caches on snapshot/FS/deletion updates, cleaned up hidden missing cards when deleting their parent topic, and guarded `scheduleFullLibrarySnapshotReload()` with `librarySnapshotMutationGeneration` against post-mutation stale overwrites.
- Lesson: Filtering missing cards directly at the shared `OverviewTree` projection layer keeps MindMap, Outline, Quick Find, stats, and collapse counts consistent with one source of truth without risking destructive metadata loss during transient moves or Trash restores.

## 2026-12-13 — iOS: flomo-inspired interaction polish, inline tag filters, direct checklist toggle, Daily Review, and Mnote widget craft

- Problem: After switching to single-column cards, note actions still required long-pressing, Home multi-select only supported delete, tapping tags pushed a legacy plain list without the bottom bar, checklists required opening the reader to toggle, Quick Capture always opened full-screen without a continuous-capture toggle, finishing an edit forced expanded readers back to half-screen, dead `LibraryFolderView`/`MemoCardView` code persisted alongside mismatched Smart Folder/Tag lists, and Widgets/Settings still displayed legacy `Mudsnote` branding and fixed dark-yellow styling.
- Fix: Added tap-accessible top-right `···` action menus (`NoteCardMoreMenu`/`HomeMemoMoreMenu`), full Home multi-select actions (Move, Pin/Unpin, Batch Tag, Delete), inline `#tag` filtering from both cards and the directory drawer (carrying active tags into new captures), direct in-card checklist toggling (`MarkdownChecklistToggle` + optimistic `AppModel.toggleChecklistItem`), a collapsible Daily Review card (`DailyReviewSelector`) and Random Note action, `.medium`/`.large` Capture sheet with a `Keep Open` continuous-capture pill, Reader detent memory (`ReaderPresentationPolicy.detentAfterFinishingEdit` + auto-expand for long notes), unified single-column cards across Smart Folders and Tags, on-disk legacy `Inbox.md` memo conversion, dead `LibraryFolderView`/`MemoCardView` removal, `Mnote` copy cleanup across iOS/Intents/Widget/localization, and adaptive Light/Dark MudsUI widgets.
- Lesson: Keeping all feed actions, tag filters, and checklist toggles directly reachable on the single-column Home stream turns local Markdown notes into a frictionless mobile thought stream while preserving full file-level safety and existing test invariants.

## 2026-12-13 — iOS: Single-column flomo-style note cards, compact grouped list, and home pull-to-refresh

- Problem: iOS Home rendered notes in a 2-column fixed-height (`142pt`) grid with liquid-glass compositing on every scrolling card, hiding `#tags`, cramping CJK/Latin previews, duplicating the first line on title-less quick notes, omitting pull-to-refresh on Home, and offering a List view with nearly identical density and missing context-menu actions.
- Fix: Converted `HomeTimelineCardSection` and `NoteGallerySection` to single-column variable-height flomo-style matte paper cards (`MudsnoteColors.noteCard` `#FFFFFF`/`#161616` + APCA `meta` `#6B7078`/`#9096A0`) with timestamp-first headers, deduplicated multi-line previews (expanded to 280 chars), full-width media/checklist previews, and `#tag` capsule strips; redesigned `HomeTimelineListSection` into a genuinely compact grouped list with full note/memo context-menu parity; added `.refreshable` to `LibraryHomeView` and updated the view-style icon to `rectangle.grid.1x2` alongside updated iOS unit and UI tests.
- Lesson: Full-width single-column cards eliminate visual cramming on mobile while separating Cards (flomo reading stream) from List (high-density scanning), and inspecting real Light/Dark simulator renders catches subtle text duplication and density overlap immediately.

## 2026-12-13 — v1.2.3: High-readability Option A bold-marker + warm-white hand-filled Mnote icon (macOS + iOS)

- Problem: The thin-outline v1.2.2 hand-doodled icon lost contrast and felt undersized at 32–48px Dock and Spotlight sizes.
- Fix: Replaced `MudsnoteAppIcon.icns`/`.iconset` and all 9 iOS `AppIcon.appiconset` PNGs with the Option A bold-marker outline + warm-white hand-filled notebook icon (~68% fill scale) on richer honey-butter paper while preserving `local.codex.mudsnote` bundle ID and signing.
- Lesson: Pairing 2x thicker marker strokes with a warm-white filled subject inside a 68% optical box keeps the casual hand-doodled look legible down to 32px.

## 2026-12-13 — v1.2.2: Unified M-series branding (`Mnote`) and V1 hand-doodled cream-paper icon (macOS + iOS)

- Problem: App display name and icon still used the legacy monochrome `Mudsnote` style while the personal app suite unified under `M+` naming and minimalist hand-doodled stationery icons.
- Fix: Updated macOS and iOS (`MudsnoteCompanion` + `MudsnoteCompanionWidget`) display names to `Mnote` (with localized `InfoPlist.strings` and `LSHasLocalizedDisplayName`), regenerated `MudsnoteAppIcon.icns`/`.iconset` and all 9 iOS `AppIcon.appiconset` PNGs from the shared `MudsUI` V1 `Mnote` master while preserving `local.codex.mudsnote` bundle ID, signing, and local library paths.
- Lesson: Keeping bundle identifiers, executable names, and storage paths stable while updating display names and localized `InfoPlist.strings` lets Finder, Dock, Spotlight, and iOS Home Screen reflect the new brand with zero data or TCC migration risk.

## 2026-12-08 — v1.2.1: Persistent Tag filter sidebar, monochrome Waterfall, distinct rail views, MudsUI chrome harmony, and stationary mode switcher

- Problem: In macOS v1.2.0, clicking a tag in 标签 replaced the left tag list
  with a note list; Waterfall cards and smart category chips displayed colored
  dots against the minimalist palette; clicking 笔记, 目录, and 标签 on the left
  rail showed nearly identical all-notes views; toolbar, rail, search, and
  new-note icons had mismatched weights, hit heights, and macOS 26
  `alignmentRectInsets` expansion; and switching between 瀑布流 and 列表 in 笔记
  teleported the toggle control between the Waterfall header and the sidebar.
- Fix: Kept the 标签 sidebar permanently on `group:tags` with a leading
  `全部标签` row (tagged notes only) and tag-filtered monochrome cards on the
  right (re-clicking an active tag or `全部标签` resets the filter); removed
  all colored dots (`categoryDot` / `●`) and non-neutral selection/pin accents
  from `LibraryGalleryItem` and `LibrarySmartCategoryChip`; gave every rail
  section a distinct layout (总览 = MindMap/Outline, 笔记 = full-bleed AI
  Waterfall or flat List + Editor, 目录 = Folder/Note Tree + Editor with
  folder-scoped monochrome card grids, 标签 = persistent Tag filter + tagged
  cards); harmonized all chrome controls to MudsUI v0.3.0 (`28pt` heights,
  `13.5–14pt .medium` SF Symbols, `34×34` unified SF Symbol rail buttons, `8pt`
  continuous radii, `NSEdgeInsetsZero` alignment rects, zero pressed darkening);
  and moved `[瀑布流 | 列表]` into a single stationary trailing toolbar item
  (`LibraryToolbarViewModeSwitcher`, `<1pt` coordinate delta across toggles).
- Lesson: Lock shared mode switchers to a single invariant chrome anchor,
  override `alignmentRectInsets` to `NSEdgeInsetsZero` on borderless SF Symbol
  `NSButton` controls under macOS 26, and cover coordinate stability and
  interactive state transitions with real-window AppKit regression tests.

## 2026-12-08 — v1.2.0: Overview redesign and AI-native Smart Waterfall

- Problem: Overview MindMap and Outline suffered from bottom-corner wire
  collisions, broken note icon tinting, cold-launch sidebar overlap, missing
  in-Overview Quick Find, and eager per-edge allocations; meanwhile the macOS
  library defaulted to a dense split list, cluttered the rail with a redundant
  "搜索" entry, mixed "标签" into the Directory ("目录") tree, and forced
  manual folder/tag organization.
- Fix: rebuilt Overview MindMap and Outline on MudsUI v0.3.0 APCA surfaces with
  unified `midY` cubic Bézier S-curves, a 256pt 2D spatial grid, batched edge
  stroking, pre-rasterized Retina tinted symbols, bounded value-type CoreText
  text caches, unbroken hairline Outline tree guides, reserved trailing action
  gutters, `⌘F` Overview Quick Find, segmented `[导图 | 大纲]` switcher, and
  spatially aware balanced-map keyboard navigation; removed "搜索" from the
  left rail, hid "标签" from the Directory sidebar, introduced
  `LibrarySmartClassifier` (UTF-8 prefix-indexed zero-I/O semantic clustering
  with Overview area deduplication), and replaced the fixed gallery grid with a
  responsive variable-height Masonry Waterfall (`瀑布流`) as the default notes
  view mode while keeping note opening non-destructive.
- Lesson: decouple visual presentation preferences from transient editor
  sessions, index spatial/keyword hot paths upfront (256pt grids and 2-byte
  UTF-8 prefix buckets), and audit rendered Retina Light/Dark snapshots early
  to catch subtle AppKit layout and compositor flaws before shipping.

## 2026-12-05 — v1.1.1: Removable opt-in menu bar status item

- Problem: Mudsnote unconditionally created an `NSStatusItem` on launch without
  `.removalAllowed` or a visibility preference, making the menu bar icon
  impossible to remove via Command-drag or Settings.
- Fix: added `showMenuBarIcon` (default `false`) in `NoteStore`, Settings, and
  the app menu; enabled `NSStatusItem.Behavior.removalAllowed` with `isVisible`
  observation so Command-dragging off the menu bar persists the hidden state
  and removes the status item cleanly.
- Lesson: regular macOS document apps should treat menu bar icons as opt-in and
  always declare `.removalAllowed` so users retain control over their menu bar.

## 2026-12-03 — v1.1.0: SQLite FTS5 search prefilter, MudsUI APCA palettes, and dynamic versioning

- Problem: FTS5 trigram indexes incurred write amplification without being wired
  into production search, macOS light-mode palettes drifted from dark-mode
  surfaces, iOS home scroll re-evaluated the full 2k-LOC view body per frame,
  and packaged macOS builds remained pinned to static `0.1.0 (1)`.
- Fix: wired normalized SQLite FTS5 trigram candidate prefiltering (schema
  v4/v13) into macOS and iOS search with exact fallback and CJK recall, aligned
  macOS and iOS light/dark palettes onto MudsUI v0.3.0 APCA surfaces with a
  ~760pt macOS editor measure, isolated iOS `LibraryHomeView` scroll state,
  bounded `OverviewMetrics.sizeCache` with `NSCache`, added single-source
  `VERSION` (`1.1.0`), and wired `scripts/package_app.sh` to inject dynamic
  version and git-commit build numbers.
- Lesson: keep index writes coupled to query prefilters, isolate high-frequency
  scroll state to leaf subviews, and source bundle version metadata from a
  single version file plus commit count so every release is traceable.

## 2026-11-15 — Faster search, archive controls and a rounded sidebar field

- Problem: mixed-script or separated terms required one contiguous phrase;
  archived search was coupled to knowledge suggestions, and the navigation rail
  lacked search. Typing repeated document highlight work and long-note snippets
  split entire bodies into lines.
- Fix: share normalized multi-term matching and highlighting, cache normalized
  titles, combine field filtering with ranking, and extract bounded matching
  snippets. Debounce highlight updates with results and only collect recent-note
  paths for recent-scope queries. Add global search to the rail and a flexible,
  rounded native search field; remove the obsolete toolbar search wrapper.
  Keep archives excluded by default with independent search/knowledge controls,
  preserving the old preference when the controls first diverge.
- Lesson: a successful index can still omit results because of scope. Make scope
  controllable, keep matching and highlighting consistent, and avoid repeating
  query work on the main thread.

## 2026-11-14 — Repair search entry and make overview navigation predictable

- Problem: the search shortcut could focus a hidden field; search counts were
  detached from the sidebar, navigation lost search scope and focused topics,
  and the map opened with branches outside the viewport. Empty topic names could
  become invisible, while every pan rebuilt geometry and breadcrumb controls.
- Fix: share search presentation across buttons, shortcuts and history, show
  result counts only during search, and let Escape clear then dismiss search.
  Restore search scope and focused topics with Back/Forward, reveal the current
  list selection after navigation, keep it through save-driven file renames,
  and improve count/empty-state readability.
  Fit the map on entry and expose zoom, fit and center controls. Display a
  fallback for blank topics without rewriting their stored text.
- Lesson: content indexing, geometry measurement and viewport movement have
  different lifetimes. Cache the ownership index and measured layout, retain
  unchanged breadcrumbs, and compute outline branch extents in one pass.

## 2026-11-13 — Browse the overview and drill into the knowledge graph

- Problem: drilling into overview topics required a secondary action, and the
  knowledge graph could only be opened from an individual note.
- Fix: click a topic to focus its branch in either presentation and use its
  fold control to expand it in place. Switch presentations with a compact icon.
  Open the whole library graph from the
  overview, click a note to inspect its local links, then locate it in the map.
- Lesson: keep topic ownership and actual note links separate. Load full card
  previews on demand so a large overview can open without reading every note.

## 2026-11-08 — Simplify navigation selection

- Problem: the blue selection dots and decorative directory/tag shapes exceeded
  the reference's intended style.
- Fix: remove the dots, restore simple folder and number glyphs, and use filled
  home, clock, and folder glyphs with the rounded selection backplate.
- Lesson: borrow the reference's visual weight while preserving familiar shapes.

## 2026-11-08 — Soften navigation glyphs

- Problem: the thin geometric rail icons did not match the supplied reference.
- Fix: use cached vector glyphs with rounded, gently irregular outlines, a
  filled selected home, a blue selection mark, and an ellipsis settings entry.
- Lesson: keep glyph geometry, selection feedback, and optical weight consistent
  while retaining the destinations and accessible labels.

## 2026-11-08 — Keep sidebar navigation responsive

- Problem: switching rail destinations rebuilt the folder tree, refreshed a
  hidden list, and reopened a note. A second scope/count row crowded the sidebar.
- Fix: reuse cached directory/tag roots, apply the destination scope once, and
  keep the current editor when browsing. Skip unchanged split-layout and icon
  work. Remove the redundant scope/count/presentation row; show the selected
  scope in the primary heading and search scope only while searching. Preserve
  visible gallery refreshes and resume interrupted note loads when needed.
- Lesson: switching a browser destination should project cached data without
  reloading an unchanged document or rebuilding unrelated surfaces.

## 2026-11-08 — Toggle overview cards in place

- Problem: browsing a title required opening its editor, and expanding a note
  could obscure the surrounding hierarchy or move the viewport unexpectedly.
- Fix: single-click or press Space to reveal content; double-click the title to
  edit. Outline reveals plain inline text; mind map reveals a compact card.
  Add a toolbar action for all visible notes. Animate neighboring nodes and connectors together while
  anchoring the clicked card. Keep preview state across map/outline switches
  and honor Reduce Motion.
- Lesson: browsing disclosure should preserve spatial context and stay separate
  from the note's editable state and saved ownership metadata.

## 2026-11-08 — Separate sidebar destinations and compact overview editing

- Problem: the icon rail mixed destinations, page headings all read Notes, and
  the expanded list and large inline editor crowded the overview canvas.
- Fix: order the rail as Overview, Recent Notes, Directory, and Tags; give each
  destination its own heading. Start Overview with the list collapsed, use
  compact inline cards in both presentations, and restore sidebar state during
  back/forward navigation. Keep Favorites accessible in Directory. Complete the
  embedded editor's layout before focusing it, and use text undo while editing.
  Keep cards content-only, with metadata and relationship panels hidden and
  compact actions revealed on hover.
- Lesson: separate browsing destinations while keeping canvas editing compact
  and preserving the surrounding spatial context.

## 2026-11-05 — Unify folder sidebar background

- Problem: the folder tree added a tinted translucent backdrop below the solid sidebar heading.
- Fix: give the source outline an opaque sidebar background while preserving its native layout.
- Lesson: custom sidebar surfaces should not also request AppKit source-list material.

## 2026-11-05 — Consolidate overview controls

- Problem: floating zoom, structure and palette controls occupied the canvas,
  while overview settings already exposed light and dark appearance choices.
- Fix: move zoom and map structure into the existing overview settings menu;
  use its appearance choice for both the map and outline. Keep the zoom slider,
  percentage readout and center action together in the anchored popover.
- Lesson: keep related settings in one entry point and share appearance state
  across overview presentations.

## 2026-11-04 — Live-reference overview and free canvas

- Problem: the overview did not match the current Mubu outline/map, navigation
  icons were too heavy, and the map stopped at a fixed canvas boundary.
- Fix: match the live reference's typography, spacing, neutral palettes and
  light/dark outline; use thin system icons inspired by the supplied GPT chrome.
  Add continuous canvas panning, blank-space context creation, persisted free
  placement, subtree drag, focus breadcrumbs and structural undo/redo. Preserve
  the normal note list and Markdown editor. Correct menu input focus, drag grab
  offsets, clipped labels and light-outline guide opacity through real-window QA.
- Lesson: inspect live states and exercise nested editing, drag and shortcuts;
  successful layout tests alone do not establish interactive fidelity.

## 2026-11-04 — Check private application updates on launch

- Problem: Macs could remain on different builds until a periodic delivery
  check, and the fixed marketing version hid their exact installed revision.
- Fix: check published updates in the background at launch and Dock reopen;
  add manual checking and revision/status in the app menu. Use the existing
  private verified-bundle service to install after exit without interrupting
  editing. Honor system proxies in GUI-launched checks. Restore nonblocking
  ordinary note navigation and persisted sidebar widths to unblock full verification.
- Lesson: source synchronization, private bundle publication and recipient
  installation are distinct stages; the app must expose its actual state.

## 2026-11-03 — Keep the Mubu recreation scoped to the overview

- Problem: the Mubu reference was applied to the whole window before the user's
  scope reply arrived; the requested scope is only the overview map and outline.
- Fix: restore the existing icon rail, search entry, note-list previews, metadata
  and thumbnails. Retain the requested icon-only compose action in the sidebar
  heading, and keep the Mubu-style overview, folding, zoom and inline editing.
- Lesson: preserve the existing library presentation when the selected reference
  applies to one content surface.

## 2026-11-03 — Mubu-style document workspace and hierarchical overview

- Problem: a full-width new-note row took space from the sidebar, and overview
  cards were laid out as a grid without expressing area ownership. The requested
  reference also called for a compact document sidebar and an outline layout.
- Fix: place an icon-only compose action beside the sidebar heading, with
  persistent search, labeled navigation and single-line document rows. Match the
  reference's purple root, outlined topics, underlined leaf nodes, bullet outline,
  compact view switch and floating zoom controls. Show the
  overview as a connected life/area/subarea/note tree, with an outline switch,
  collapsible branches, map zoom and fit. Reuse original notes and the inline
  editor; save before switching or folding an edited branch, and remember the
  selected presentation.
- Lesson: map and outline must project one ownership tree; associations must
  not duplicate notes or introduce a second save path.

## 2026-11-03 — Consistent workspace surfaces and compact navigation

- Problem: rail icons were too large and stayed dim on hover; changing pages
  exposed different background grays and the overview repeated visual structure.
- Fix: use fixed-size rail glyphs with brighter hover strokes, consistent spacing
  and neutral selection; reconcile pointer feedback across tracking areas. Share
  one page surface across the library, overview, editor and gallery. Remove the
  repeated overview root, decorative area icons, card borders and button bezels;
  make card creation and existing-note linking distinct actions.
- Lesson: compare pointer entry and exit as well as static screenshots, and keep
  page surfaces in one palette instead of independently styling each host.

## 2026-11-02 — Notes-style workspace navigation

- Problem: navigation feedback and icon details were inconsistent, and separate
  sidebar borders introduced a visible seam.
- Fix: keep the Notes-style title/preview/metadata list and image thumbnails;
  refine hover and selected states, make the rail/list background continuous,
  and keep ordinary note creation separate from explicit overview card actions.
  Header navigation remains functional without requiring a pixel-identical clone.
- Lesson: retain the user's chosen note-list model while refining interactions
  and shared surfaces; document targeted checks and actual rendered acceptance.

## 2026-11-02 — Separate note creation and restore pointer feedback

- Problem: opening the overview redirected ordinary sidebar, toolbar and menu
  new-note actions into cards, and new overview controls lacked hover feedback.
- Fix: keep ordinary creation in the full editor and add a dedicated new-note
  action inside the overview. Restore visible pointer feedback for overview
  controls/cards and use appearance-aware hover fills in sidebar note rows.
- Lesson: creation behavior belongs to the invoked control, not whichever page
  happens to be visible; custom borderless controls need explicit hover drawing.

## 2026-10-29 — Connected overview with in-place note editing

- Problem: the library only showed individual notes; principles, life areas and
  related plans could not be explored together without leaving the current page.
- Fix: add a persistent overview, editable principles, areas and subareas, linked
  note cards with body previews, and a compact navigation rail. Clicking a note
  expands the existing editor inside its card. Collapse and navigation preserve
  the normal autosave, rename and conflict protection; removing a card keeps its file.
- Lesson: an overview should organize existing documents, not introduce a second
  copy or a second independent save path for the same text.

## 2026-10-28 — One owner for floating notes

- Problem: launching installed and development copies could create separate
  floating windows and competing shortcuts; file aliases could also bypass reuse.
- Fix: acquire a process lifetime lock before stores and shortcuts, hand launch
  requests to the existing app, and reuse floating windows by their current file
  identity, including hidden windows and aliases.
- Lesson: window identity must be enforced across processes as well as within
  the app; disposable verification needs its own complete storage namespace.

## 2026-10-28 — Tag input and editor focus

- Problem: Chinese tag composition could be interrupted, confirming tags moved
  the caret to a new line, and dismissing the tag field could steal focus.
- Fix: Let the input method finish composition, preserve the document selection
  when adding tags, respect focus changes, and use UTF-16 ranges for floating
  editor suggestions after emoji or combined characters.
- Lesson: Metadata input must preserve document text and follow the field
  editor's event lifecycle rather than reuse its confirmation keystroke.

## 2026-10-22 — Floating-note titlebar context menu

- Problem: Floating notes had no close action in the top drag area.
- Fix: Add a native right-click menu with Close, saving pending edits before
  closing and keeping the window open if saving fails. Correct drag-area hit
  testing to use parent coordinates so the titlebar receives mouse events.
- Lesson: Borderless panels need an explicit close action that honors the
  editor's persistence guard.

## 2026-10-22 — Include the primary floating draft in the library

- Problem: The hotkey's primary floating window stored only a draft, so the
  library's file-backed floating group could not show it.
- Fix: Prepare one persistent Markdown note before opening the primary window,
  recover the existing draft into it, retain its URL across launches, and
  validate the library snapshot when a newly floating file is not indexed yet.
  Floating documents in legacy folders are included individually through the
  existing external-document projection, without moving notes or attachments.
- Lesson: Test the primary legacy-draft entry path as well as existing files.
  Conversion checkpoints preserve retries; failed writes retain the original
  draft and diverged external content is never overwritten. Git rollback leaves
  the converted Markdown file intact and discoverable in the library.

## 2026-10-21 — Mac floating-note priority and personal updates

- Problem: Open floating notes could appear below ordinary pins, empty knowledge
  relations occupied editor space, and footer metadata had mismatched alignment.
- Fix: Add a separate floating-note group above pins (including bounded result
  selection), hide empty relations and their space, and align footer metadata
  on one baseline. Add isolated Git-based Mac update checks, verified candidate
  packaging, recoverable installation and rollback receipts.
- Lesson: Rank priority groups before truncating results. Keep app version
  updates separate from note synchronization and never replace an active app.

## Iteration Count

As of 2026-09-19, this prototype records 303 implementation iterations, including the initial MVP.

## Iterations

### Simplify macOS library chrome and note metadata
- Problem: Sidebar controls, empty tag rows, separate timestamps, and boxed relations competed with note content.
- Fix: Move the file-tree switch to the toolbar, hide the all-notes count, use small overlay scrollers, tighten document tabs, hide empty tag rows until explicitly adding a tag, blend relations into the document, and place both timestamps at the bottom right.
- Lesson: Keep optional metadata out of the reading path while preserving its actions.

### Preserve references and keep both versions after conflicts
- Problem: Moving or renaming notes broke relative references, code examples created false knowledge relations, and continuing after an iOS save conflict could silently overwrite the other version.
- Fix: Maintain note references during macOS note/folder moves and renames, restore originals when a move fails, share code-aware link parsing and refresh cached relations. On iOS, keep conflict protection while editing and offer Save a Copy without changing the original.
- Lesson: Normal organizing actions should preserve meaning automatically; conflict recovery should make keeping both versions the simple choice.

### Steady macOS relation actions and easier tab closing
- Problem: Suggestion actions shifted with title length, reasons truncated despite spare row space, and tab close controls had small hit areas and ambiguous accessibility names.
- Fix: Let reasons use remaining row width while preserving note titles, align citation actions at the trailing edge with taller hit areas, and enlarge tab close targets with note-specific accessibility labels.
- Lesson: Stable action placement and clear targets improve compact controls without adding visual weight.

### Quiet tags and directional references on macOS
- Problem: Tag pills competed with the document, relation text lacked contrast, and hierarchy grouping hid the direction of references in an always-fixed panel.
- Fix: Use plain tag controls with explicit removal menus, brighter relation titles, separate outgoing/incoming references and suggestions, prevent repeated acceptance, and let relations scroll after the document unless manually pinned.
- Lesson: Confirmed link direction and suggested similarity are distinct projections; supporting controls should remain readable without competing with the note.

### Complete macOS file-tree actions and responsive relations
- Problem: Tree notes lacked deletion and other lifecycle actions, shared commands could target a hidden list selection, and knowledge relations waited before recomputing on each visit.
- Fix: Share the compact pin/move/reveal/delete menu, route tree commands to its selected note, support Return/Delete, fix reveal-in-list scope, and remove Markdown copy/export entries from contextual menus. Reuse recent relation results while refreshing asynchronously without a fixed delay.
- Lesson: Navigation surfaces must share action behavior as well as appearance, and cached secondary content should refresh without delaying the current document.

### iOS capture and reader responsiveness
- Problem: New notes showed a decorative caret beside the input caret and raw Markdown, title-only notes had no double-tap editing target, and reader presentation repeated document parsing.
- Fix: Remove the capture location picker and decorative caret, render Markdown while typing, enable title double-tap editing, cache reader projections, and choose editing sheet height before presentation. Voice transcription defaults to Mandarin Chinese.
- Lesson: Keep one native insertion caret, preserve Markdown during input composition, and keep full-document work out of repeated presentation updates.

### Consistent macOS sidebar modes
- Problem: The new-note and sidebar icons had different visual sizes, and tree/list switching replaced the entire header abruptly.
- Fix: Fit both toolbar glyphs within the same bounds, share the scope/count header between modes, and reveal switched content with a short fade that respects Reduce Motion.
- Lesson: Preserve navigation chrome and geometry while changing the content presentation.

### Reliable macOS file-tree navigation
- Problem: Opening an uncached note from the file tree could leave the editor loading because the hidden list still selected another note; the header arrow and row motion were confusing.
- Fix: Validate asynchronous loads against the current document URL, label the all-notes action explicitly, and update folder disclosure without animated row movement.
- Lesson: Document identity must be shared across navigation surfaces, while each surface may retain its own selection.

### Compact macOS sidebar navigation
- Removed Recent, Favorites, and Home from the sidebar. The file tree/list header now sits directly below the toolbar, and list mode starts with all notes while preserving pinned ordering and the selected sort order.
- Folder and tag scopes keep a compact return-to-all-notes action in the header.

### Main-window tag completion and iOS backlinks
- The macOS library editor now offers live tag suggestions for `#`, including existing tags and inline creation; confirmation removes the token from prose and updates the tag bar, preserving Unicode text before the tag.
- iOS readers now list notes that link to the current note and open them with the existing back navigation. References refresh with library changes, exclude code examples and self-links, and report a retry action if loading fails.

### 303. Place iOS edits at the tapped text and simplify directory navigation

- Problem: Double-tapping the reader discarded the tapped text position; the drawer pushed the whole page aside and tags required one row each.
- Fix: Map double-tap coordinates back to the Markdown body selection, slide the directory over a stationary page with swipe-to-close, and remember the choice between compact tag chips without counts and the tag list.
- Lesson: Reader-to-editor transitions must preserve source positions, while drawer gestures and dense tag navigation should remain independent of vertical scrolling.

### 302. Keep gallery selection stable and search the visible recent scope

- Problem: Refreshing image previews removed the selected gallery card's highlight. Bulk selection repeatedly scanned the entire gallery, and recent-category search omitted imported notes that were visible but had never been opened.
- Fix: Update thumbnail pixels in place, index gallery note positions once per projection, and defer hidden gallery projections. Search the same 80 recently edited notes shown by the category, including full-body matches; the all-notes scope remains broader.
- Lesson: Background presentation updates must preserve selection and keyboard targets, and a search scope must agree with the list it filters.

### 301. Refresh open image attachments without replacing editor state

- Problem: External image updates refreshed library thumbnails but left the open body stale. Manual floating-panel resizing did not notify the window delegate, bypassing the existing shadow and blur suppression.
- Fix: Reload matching attachment cells in place, bypass stale decoded pixels, and preserve text and selection. Emit resize-start and resize-end notifications around the custom edge drag.
- Lesson: Visual refresh should update presentation without reloading editable content; custom window gestures must drive the lifecycle expected by their chrome.

### 300. Refresh externally changed image thumbnails

- Problem: Replacing, deleting, or restoring an attachment at the same path left stale list and gallery previews, including cached failures.
- Fix: Observe image file changes, map physical event paths back to registered roots, invalidate the affected thumbnail and pending decode, and refresh matching rows and cards without rebuilding note search results. Directory changes and dropped events clear all thumbnails.
- Lesson: File-backed preview caches need invalidation for both successful and failed loads; canceled decodes must not remove a newer request.

### 299. Responsive library category switching

- Problem: Category switches rebuilt the hidden folder tree and reread shared pin files for every note while counting favorites.
- Fix: Read pins once per count/filter batch, rebuild the scope-dependent tree when revealed, reuse date boundaries while grouping rows, and skip clicks on the active category.
- Validation: A 1,200-note isolated navigation benchmark checks counts across repeated Favorites, Home, and Recent switches and bounds synchronous work to 150 ms.

### 298. Sidebar category hover feedback

- Problem: Recent, Favorites, and Home gave no visual feedback when hovered.
- Fix: Track pointer entry and exit and use the sidebar's rounded hover fill, preserving the selected category's appearance.
- Lesson: Custom navigation controls need the same pointer feedback as native list rows.

### 297. Inline tag creation

- Problem: Adding a tag interrupted note editing with a modal dialog.
- Fix: Replace the dialog with an inline autocomplete field in the note's tag row, with Return to confirm and Escape to cancel.
- Lesson: Lightweight metadata edits should stay in context and preserve the editing flow.

### 296. Discoverable tag editing and management

- Problem: Creating tags required inline syntax, global deletion was hidden, and only twelve tags were shown.
- Fix: Add a note-level tag button, sidebar add/manage actions, existing-tag selection, and library-wide rename/merge. Distinguish removing a tag from one note from deleting it everywhere, and expose all tags. Scope bulk changes to library roots and explicitly open external notes, with progress feedback and duplicate-submit protection.
- Lesson: Common metadata actions need visible entry points and clear mutation scope.

### 295. Simpler sidebar typography

- Problem: Sidebar navigation, note rows, groups, and counts mixed five font sizes and several competing weights.
- Fix: Use 14-point primary text and 12-point supporting text, with regular and medium weights; keep selection emphasis in color and background.
- Lesson: A small type scale makes dense navigation easier to scan.

### 294. Positional title formatting stays in the title

- Problem: Splitting or moving the first line into the body retained its automatic heading font and paragraph kind.
- Fix: Track the original style beneath automatic title formatting and restore it when that text leaves the first paragraph; preserve explicit body headings.
- Lesson: Positional presentation needs provenance so it can be removed without clearing intentional formatting.

### 293. Readable, balanced leading toolbar icons

- Problem: Fixed toolbar templates retained an undersized symbol scale and different intrinsic image dimensions.
- Fix: Increase the source symbols and normalize both glyphs to 18-point height within the same 24-by-22-point canvas, preserving their aspect ratios.
- Lesson: Match visible glyph size as well as stable button geometry.

### 292. Stable sidebar toolbar icons

- Problem: Collapsing the sidebar changed the toggle icon size and rebuilt its button with a different bezel and wrapper.
- Fix: Keep both leading toolbar actions in fixed-size wrappers with fixed-size template images and unchanged buttons, preventing AppKit from rescaling symbols in the sidebar region; sidebar transitions update only visibility labels and the separator.
- Lesson: Navigation state should not change toolbar action geometry.

### 291. Editor typing and external table paste

- Problem: Typing repeatedly invalidated title layout and synchronously laid out the entire document; external tables were flattened into paragraphs.
- Fix: Restart the native caret blink cycle after click repositioning; preserve unchanged title and metadata styles, constrain tag layout to the title, coalesce library word-count/footer work, and avoid serializing quick-capture content just to show a placeholder. Import native HTML/RTF table cells and rectangular tab-separated clipboard text as Markdown tables.
- Lesson: Keep layout and serialization out of the per-keystroke path; preserve clipboard structure before normalizing inline formatting.

### 290. Narrower library sidebar

- Problem: The sidebar took too much horizontal space from the editor and its minimum width prevented a compact layout.
- Fix: Reduce the default sidebar width from 280 to 240 points and allow resizing down to 220 points, while preserving saved custom widths. Hide the redundant scope title during search so the result count and scope control fit in the narrower header.
- Lesson: A two-column library should give reading and writing the larger share of the window.

### 289. Responsive search and readable knowledge relations

- Problem: Tree-mode searches hid their results, search-field editing keys prematurely flushed the typing debounce, superseded searches continued until the next debounce fired, and rapid note switches started unnecessary relation scans. Relation suggestions were squeezed into one small horizontal row.
- Fix: Temporarily show the results list during a search and restore the saved tree/list preference when cleared. Reserve immediate search execution for result navigation and Return, cancel superseded work immediately, coalesce relation refreshes during fast navigation, clear stale relation actions, and cancel relation work on window close. Show suggestions in separate readable rows with a collapsible relationship panel.
- Lesson: Keyboard editing should remain cheap, background work should follow the latest selection, and secondary actions need enough space to remain legible.

### 288. Publish floating-note autosaves to the library

- Problem: Floating editors saved only draft snapshots, leaving their backing Markdown files empty or stale in the library.
- Fix: Publish file-backed floating edits on the serial background persistence queue, retain drafts until successful writes, track committed baselines across queued revisions, and preserve external edits in conflict copies. Restored floating drafts resume autosave without closing the window.
- Lesson: A recoverable draft and a published document are separate states; both must be handled explicitly.

### 287. Stable sidebar view switch

- Problem: Tree and list presentations used separate headers with different typography, insets, and switch positions; the tree switch scrolled with its group row.
- Fix: Share one fixed header and one 28-point switch target across both presentations, use matching semibold titles, and distinguish the destinations with folder and framed-list symbols. The fixed file heading retains folder-section collapse behavior.
- Lesson: A presentation switch should preserve the control's identity and position as well as the current note and focus.

### 286. Single sidebar outline

- Problem: A custom inset border duplicated the native sidebar outline, creating a nested panel appearance.
- Fix: Fill the native sidebar surface without an additional border, corner mask, or inset; keep native window controls in place.
- Lesson: Let the system sidebar host own its outer boundary.

### 285. Sidebar panel with integrated window controls

- Problem: The navigation background started below the titlebar, visually detaching the traffic lights from the sidebar; navigation arrows crowded the top row.
- Fix: Extend an inset rounded sidebar surface behind native window chrome, retain standard traffic-light placement, and group compose and the sidebar toggle on the right. Keep history controls available through toolbar customization.
- Lesson: Treat the sidebar and its window-control row as one surface while preserving native window behavior.

### 284. Pro review safety corrections

- Problem: Concurrent new-note creation could overwrite another writer, failed loads could publish incorrect tab identities, folder moves left inactive tabs stale, and manual CI lacked a usable diff base.
- Fix: Reject file collisions and retry, commit tab identity after load, remap every affected tab, explicitly select the CI platform, and normalize filtered-search whitespace.
- Lesson: Advisory findings require local reproduction; filename availability is not a reservation.

### 283. Compact titlebar, sidebar compose, and safe export

- Problem: Excess toolbar and creation-date spacing pushed the note downward, compose belonged to the editor toolbar, and exporting could remove the original or an existing destination on failure.
- Fix: Use compact native chrome, align the search field, move compose above the sidebar, and tighten metadata spacing. Export reads the saved document before atomic replacement. Add opt-in eight-variant layout ablation and three export safety regressions; enable testability for Release verification.
- Lesson: Measure spacing contributors independently and verify failure paths with real files in isolated fixtures.

### 282. Integrated Mac titlebar and reliable regressions

- Problem: Sidebar padding accumulated across containers, the titlebar mixed circular and rectangular controls, and stale tests obscured local-note link failures.
- Fix: Narrow navigation insets, remove titlebar rules, soften and align tab controls, restore optional editor tools, render local note links as navigable text, and count actual files when moving folders to Recently Deleted. Update fixtures for the unified title/body editor and keep AppKit test events running until Swift Testing reports its result.
- Lesson: A zero exit code without a completed test summary is not verification; check the runner as well as the assertions.

### 281. Calmer, more readable Mac sidebar

- Problem: Repeated sidebar headings, deep note insets, and saturated selections crowded the two-column navigation.
- Fix: Consolidate the list header and view switch, remove the redundant brand heading, widen the minimum sidebar, and use compact section labels, balanced note insets, and translucent theme selections.
- Lesson: Allocate sidebar space to readable note titles and use typography and spacing to distinguish navigation from content.

### 280. Continuous two-column sidebar surface
- Problem: Tree mode nested an opaque dark surface, a black tint, and large top corners inside the full-height sidebar material, creating a sharp color seam below the toolbar and making navigation look like a card pasted into the window. Switching modes could also replace the list's previous scope with an ordinary folder selection made in the tree.
- Fix: Tree and list content now share one full-height native sidebar material from titlebar to bottom, with the redundant background, tint, and inner corners removed. Tree and list remember independent scopes while the explicit “以列表显示” actions still carry the requested folder or note into the list.
- Lesson: A unified navigation column needs one material owner, and changing its presentation should restore that presentation's context rather than reuse incidental selection from the other mode.

### 279. Unified two-column Mac library navigation
- Problem: The macOS library permanently split navigation, note browsing, and editing across three panes, so selecting a folder was required before its files became visible and compact windows lost too much writing space.
- Fix: The stable macOS library now uses one persistent navigation sidebar beside the editor. A toolbar button in the former Add Folder position switches between a folder-and-note outline and the existing scoped note list; the first list visit opens Recently Edited, folder and note context menus can move directly into the matching list scope, the active editor is preserved while browsing folders or switching modes, and the chosen mode plus the wider sidebar width persist across windows. New Folder remains available from folder context menus.
- Lesson: Tree and list are two presentations of one navigation responsibility; preserving the document while changing browsing context keeps layout changes from interrupting writing.

### 278. Consistent capture projection and full-library performance
- Problem: A text-only iOS capture updated the visible list without invalidating the store's in-progress metadata page, so loading the next page could replace the new projection with stale inventory; the Recent list could also grow beyond 24 items. The macOS full-library path returned every requested result but still maintained a bounded-result heap before its final sort.
- Fix: Filesystem mutations now invalidate in-progress iOS inventory state, immediate capture projections preserve pinned/modified ordering and the 24-item Recent bound, and a large-library regression covers saving across a pending metadata page. Directory coordination now has a real file-presenter control instead of attributing existing exclusive-create behavior to the coordinator. Full-result macOS search appends matches directly before one final sort, with production-limit projection and 1,500-result search performance gates.
- Lesson: An immediate UI projection and a deferred inventory must share one invalidation contract; ablation evidence must change only the mechanism being measured, and an intentional unbounded result contract should avoid bounded-selection work it no longer needs.

### 277. Measured iOS capture and recovery latency
- Problem: A durable foreground save still kept the composer in its sending state until a full File Provider inventory completed, cold launch replayed every queued attachment before revealing the library shell, and replay removed items one at a time by coordinating, decoding, encoding, and replacing the entire queue file after each success.
- Fix: Successful captures now publish their exact in-memory projection immediately and finish the save interaction without rescanning the library; attachment captures reconcile their additional inventory in one silent debounced refresh, with rapid captures coalesced together. Startup validates and loads the durable queue, reveals the interactive shell with pending status, then performs replay and indexing. Replay batches completed IDs into one merge-safe queue commit while retaining idempotent crash recovery, transient-failure progress, irrecoverable-item preservation, and entries concurrently added by another process.
- Lesson: Durability boundaries should remain synchronous, but derived inventory work can follow the interaction; idempotent recovery journals make batched cleanup both faster and crash-safe when the final commit removes only known completed IDs from freshly loaded state.

### 276. Durable File Provider quick-note saves
- Problem: iOS foreground capture bypassed both File Provider coordination and the durable replay queue, persisted directory bookmarks without the documented minimal format, and bounded filenames by characters instead of bytes. A transient provider write or a multibyte title could therefore surface “Couldn’t Save Quick Note,” while the interrupted-save UI fixture no longer exercised the real foreground path.
- Fix: Directory bookmarks now use and migrate to the minimal iOS format, reject lost external-folder scope before the library is treated as writable, and clear their format metadata with the authorization. Foreground capture coordinates the existing selected directory while creating attachments and the Markdown note, limits filename components by UTF-8 bytes, and moves an otherwise valid draft into the existing durable replay queue if the direct provider write fails. Diagnostics record only the failing domain/code, and the recovery tests now inject a fault at the real foreground-write boundary instead of filling an unrelated queue.
- Lesson: File Provider success requires a valid security scope, coordinated access to an existing directory, byte-safe child names, and a durable second path whose tests fail at the same boundary as production.

### 275. Immediate macOS tag and note-link guidance
- Problem: Typing a bare `#` or `@` started an asynchronous tag or note lookup while simultaneously hiding the suggestion panel, so cold indexes and empty result sets looked like the feature did nothing.
- Fix: The macOS editor now opens the suggestion panel immediately with non-selectable typing guidance, replaces that guidance as indexed tags or related notes arrive, and lets Return continue normal editing when only guidance is visible.
- Lesson: Trigger characters need immediate, stable feedback; asynchronous enrichment should update an already-visible interaction instead of controlling whether the interaction exists.

### 274. Compact macOS tag layout and reversible library migration
- Problem: The macOS metadata tag bar depended on an empty editor paragraph for vertical clearance, so the body sat one line too low; deleting that paragraph could instead place the first body line underneath the tag chips. Historical notes also retained inline `#tags` in their prose even after front matter became the canonical tag location.
- Fix: Tagged macOS notes now use the tag bar itself as the only title-to-body spacer and reapply its measured paragraph reserve after every text mutation. A dry-run-capable batch migration scans configured note roots, atomically moves eligible inline tags into deduplicated front matter, preserves surrounding source structure, skips code spans and fenced code, and rolls back already-written files if any write fails.
- Lesson: Overlay metadata must own real layout space instead of borrowing a blank content line, and a library-wide format transition needs preview, source-preserving writes, idempotence, and an external recovery copy before touching user files.

### 273. Hardware-accountable performance gates
- Problem: the hosted macOS runner still measured 220 ms for the strict 100 ms projection contract even in Release, while the same optimized test passes on the controlled delivery machine. Absolute wall-clock microbenchmarks are not portable across contended shared hardware.
- Fix: CI now runs the complete correctness suite and proves the Release product builds, while local full verification additionally enforces the unchanged Release performance budgets on the known delivery hardware. The product code and its thresholds remain untouched.
- Lesson: correctness belongs on every runner; absolute interaction budgets belong on controlled hardware whose results are comparable. Separating those responsibilities is more truthful than either weakening a threshold or adding code solely for CI timing.

### 272. Release-mode performance contracts
- Problem: isolating performance tests removed correctness-suite contention, but CI still measured the unoptimized Debug test binary and reported 199 ms for a projection whose shipped Release implementation is held to a 100 ms interaction budget.
- Fix: the full macOS gate now runs correctness tests in Debug and the unchanged performance thresholds against an optimized Release test bundle, which also proves the production configuration builds. No product algorithm or threshold was changed to accommodate the runner.
- Lesson: performance automation must measure the artifact users receive; optimizing code solely to satisfy Debug instrumentation would add complexity without improving the shipped experience.

### 271. Deterministic concurrency and performance verification
- Problem: Once CI consumed the real push base/head range, shared-runner scheduling exposed tests that measured queue-start delay instead of the operation under test, cancellation checks that counted work completed before cancellation, a fixed sleep that could observe note suggestions before their task finished, and performance baselines competing with the full parallel correctness suite.
- Fix: concurrency tests now signal from dedicated queues before starting latency assertions, cancellation tests pause at the first indexed read and verify that no additional work occurs after cancellation, note-suggestion tests await their owning task and fail at structural preconditions instead of indexing missing output, and the full macOS gate runs unchanged performance budgets in a separate measured batch.
- Lesson: deterministic automation synchronizes on semantic boundaries; it does not infer readiness from elapsed sleep, conflate scheduler delay with product latency, or weaken a performance contract to accommodate shared infrastructure.

### 270. Lossless hierarchical tags and accountable release verification
- Problem: iOS treated a hierarchical tag such as `#area/topic` as `#area` plus visible `/topic`, which could silently alter the note title and filename during capture. Removing inline tags also left spaces before punctuation, the one-note home count read “1 Notes,” the compact capture destination clipped “Top Level,” and CI compared iOS changes against `origin/main` after landing on `main`, so relevant focused UI tests were skipped. The optimized macOS app could also outlive its unowned application delegate and remain running without opening a window.
- Fix: macOS and iOS now share a segment-validating hierarchical-tag contract, keep invalid partial paths visible, remove migrated tags without damaging punctuation spacing, and cover the complete capture-to-reader flow. The iOS count uses correct singular grammar, the destination control keeps its full label in the one-row toolbar, and verification consumes the workflow's exact base/head range while routing capture, tag, reader, and design-token changes to their owning UI regressions. The macOS entry point explicitly owns its delegate for the full event-loop lifetime.
- Lesson: Cross-platform Markdown syntax must be one lossless data contract, optimized release ownership must be explicit, and a focused verification gate is trustworthy only when both its diff range and source-to-test routing are executable tests of the real workflow.

### 269. Unified Markdown tags, note mentions, and iOS editing chrome
- Problem: Existing inline Markdown tags remained mixed into note prose, iOS quick capture and document editing exposed different toolbars, the iOS title stayed pinned while the body scrolled, and checklist markers could render off the text baseline.
- Fix: macOS and iOS now migrate eligible inline `#tag` tokens out of visible prose into canonical note-tag metadata while preserving Markdown storage, code spans, fenced code, headings, and link fragments. Typing `#` presents a prominent live tag chooser; Space, Return, or a chosen result confirms the tag and renders it in a dedicated tag bar. Typing `@` presents ranked notes and inserts a portable relative Markdown link. iOS quick capture and document editing now share `#`, `@`, checklist, attachment, recording, and save actions without standalone Bold, More, or `Aa` buttons; selected text exposes Bold from the native edit menu. The title and tag header scroll with the body, and checklist icons align to their actual text line.
- Lesson: Tags can remain real Markdown metadata without occupying prose, while capture and editing should share one completion model and one visible metadata home.

### 268. Safe external HTML links
- Problem: A `file://` HTML link could be treated as an internal Markdown document, and deleting that unsupported document moved it into Mudsnote's Trash even though Recently Deleted only displays note files.
- Fix: Existing local HTML and other non-note file links now open through macOS in their default application instead of entering Mudsnote's document lifecycle.
- Lesson: Link routing should establish the file-type boundary before an external file can reach note editing or deletion.

### 267. Compact translucent macOS link editor
- Problem: The add/edit-link sheet used a large opaque 420-by-260 layout that visually overwhelmed both the library editor and floating notes.
- Fix: The shared macOS link editor now uses a compact 332-by-156 focus-capable borderless transparent window with an independently faded under-window material, a left-aligned title sharing the input column, two single-line form rows, restrained translucent input fills, and smaller controls while preserving reliable typing, Return-to-confirm, Escape-to-cancel, and existing link behavior. Opening it from selected text also dismisses the selection toolbar behind the sheet.
- Lesson: A short contextual form should read as a lightweight extension of the editor, not as a separate full-size document window.

### 266. Aligned macOS selection toolbars with persistent highlight visibility
- Problem: The floating-note selection toolbar diverged from the library editor, exposed underline and strikethrough instead of link creation, and macOS selection painting visually covered an applied text highlight.
- Fix: Both macOS editors now present the same conversion-first (Aa), bold, italic, highlight, and add-link controls. Floating notes use the library-style conversion submenu, link creation opens the shared link editor, underline and strikethrough are removed from the selection toolbar, and the selection tint is translucent so the underlying highlight remains visible.
- Lesson: Shared editing surfaces should expose one formatting contract, and transient selection feedback must preserve meaningful document formatting beneath it.

### 265. Title-level metadata tags and consistent iOS reader editing
- Problem: Tags were still rendered and persisted as ordinary body hashtags, iOS rich editing left an extra visual line between the title and body, finishing an edit kept the reader expanded, and the half-height sheet exposed home controls through its lower corners.
- Fix: macOS and iOS now treat front-matter tags as the canonical note tags, collect newly completed tag tokens into a dedicated removable tag bar directly below the title, and leave hashtags elsewhere as ordinary text. iOS uses the same separated title, tag, and body hierarchy while reading and editing, hides all front matter, returns to the medium detent after saving, and covers the full lower corner area behind the half-height sheet. Inbox memo tags use a hidden per-memo metadata marker instead of visible body lines.
- Lesson: Metadata should have one storage boundary and one visual home; embedding it in content creates inconsistent editing, indexing, and cross-platform behavior.

### 264. Compact iOS sidebar utilities and readable tags
- Problem: Attachments, Recently Deleted, and a duplicate Settings entry occupied a full Library section in the iPhone folder drawer, while All Tags sat in a separate card above low-contrast chips and made the tag area feel fragmented.
- Fix: The iOS drawer now keeps Attachments and Recently Deleted as two icon-only actions in one compact row, removes the Library heading and duplicate Settings row, and folds the all-tags destination into the Tags heading. Individual tags use full-width rows with a distinct tag mark, readable names, note counts, chevrons, and a complete tap target.
- Lesson: Secondary library tools should stay compact, while frequently scanned metadata benefits from one continuous hierarchy instead of separate summary and content cards.

### 263. Canonical pin metadata for overlapping library roots
- Problem: macOS could configure both a library folder and one of its descendants, then write pins into the descendant's `.mudsnote/pins.json`. iOS reading the outer library saw only the outer pin file, so macOS displayed more pinned notes than iOS.
- Fix: Shared pin reads now consolidate descendant pin files into the outermost configured library root, rewrite their paths relative to that root, and clear the migrated descendant list only after the outer write succeeds. Future pin and unpin operations also choose the outermost owning root.
- Lesson: Metadata shared through a folder tree needs one canonical ownership boundary; choosing the most specific matching directory fragments cross-device state when configured roots overlap.

### 262. Cross-platform note mentions, home navigation, and metadata cleanup
- Problem: macOS and iOS could not insert links to relevant notes from the editor, macOS hid its all-notes home scope, legacy macOS pins could remain absent on iOS, and tags lacked a complete cross-platform deletion path. iOS also exposed capture front matter while rich-editing and left a visible gap below its half-height reader, while showing the macOS floating note could reveal the main window.
- Fix: Both editors now offer ranked note suggestions after `@` and insert portable relative Markdown links. macOS exposes a Home source alongside folders, retries migration into the shared pin file whenever pins are read, and can remove a tag from front matter and visible inline Markdown across the library. iOS editing projects only the note body in both rich-text and Markdown-source modes while preserving all front matter, and its half-height reader fills the bottom safe-area seam. Floating-note activation now keeps unrelated macOS windows ordered out when the application was hidden.
- Lesson: Cross-device state should converge through one shared schema at every read boundary, while editor presentation may hide storage metadata only if writes reconstruct the original document contract.

### 261. Direct iOS foreground capture and event-scoped recovery warnings
- Problem: Foreground Quick Note still converted a File Provider destination into pending-queue path metadata before writing, so a valid draft could be rejected as a damaged pending capture on iPhone. Historical preserved recovery files also triggered the same warning again on every launch.
- Fix: Foreground capture now creates attachments and a collision-safe Markdown file directly inside one security-scoped access window, without queue entries, pending target reservations, write claims, or receipts. Note open, rename, move, duplicate, and delete resolve their paths after security-scoped access begins. Preserved recovery files remain visible as diagnostics, while the warning toast is reserved for damage newly discovered during the current run.
- Lesson: A recovery queue should serve external or interrupted work, not sit in the foreground write path; persistent diagnostics and newly discovered recovery events are separate UI states.

### 260. Pro-reviewed capture integrity and bounded iOS inventory
- Problem: Distinct captures with identical text could collapse into one file, same-time attachments could reuse a path, queued work could follow a later library switch, and one damaged recovery sidecar could make the whole draft appear damaged. The Notes page also limited only rendered rows while still enumerating and parsing the full File Provider library, and restored UI behavior was weakly covered in CI.
- Fix: Pending writes now carry a stable library identity and own durable target claims and completion receipts, so replay is idempotent per operation without equating identical user content. Attachment paths are operation-unique and reject different existing bytes; queue initialization uses exclusive creation; pending notes remain visible from the durable queue; partial draft recovery restores healthy text and attachments. iOS library inventory now advances in 40-note actor-owned pages as scrolling reaches the footer, excludes Markdown under `Attachments`, and invalidates metadata caches when the underlying file identity changes. macOS standalone and floating editors now use the same conflict-preserving save contract as the library. Folder and sidebar preferences are library-scoped, selected rows expose accessibility state, the top extension uses real material, and CI requires the capture, folder-selection, and top-material UI regressions.
- Lesson: Capture identity is the operation, not its bytes or preferred filename; recovery state must stay bound to its authorized root; and pagination is real only when it bounds filesystem inventory and metadata work below the view layer.

### 259. Restore reset-discarded project integrations
- Problem: A local `main` reset moved the project from the previously integrated 2026-08-13 line onto a divergent macOS editing branch. The later branch retained newer title, launch-cache, iOS pagination, and capture-queue work, but silently dropped the accepted iOS top material and the macOS knowledge graph, knowledge relations, responsive deletion, and transition-stability work.
- Fix: The discarded line is now forward-merged onto the latest project state. macOS regains its local hierarchical knowledge index, relation card, native graph, optimistic serialized deletion, and complete-frame note switching while keeping the newer unified title editor and presentation cache. iOS regains the continuous native top material, descendant folder scope, security-scoped capture preparation, and a visible selected-folder indicator while preserving folder-directed new notes, incremental list loading, and the current recovery queue.
- Lesson: A task receipt that says “integrated” is not sufficient evidence after branch movement. Delivery must verify ancestry from the current `main`, and divergent UI work must be reconciled as a forward merge so newer replacements are not overwritten by an older tree.

### 258. File Provider-safe iOS pending-note creation and recovery
- Problem: Quick capture coordinated a not-yet-created Markdown destination as an existing merge target. A File Provider-backed folder could reject that create even though local-directory tests passed, so every new capture stayed pending and launch replay repeated the same generic failure. Filename conflicts were also treated as terminal instead of selecting another destination.
- Fix: New pending notes now use the same non-overwriting creation primitive as standalone notes, publish the actual created path immediately, and recover a raced filename to a deterministic alternate Markdown file without overwriting either note. The queue retries transient cleanup failures; only structurally invalid entries leave the active queue, and their preserved recovery warning remains visible across launches. A still-failing capture now includes the underlying write reason instead of hiding it behind a generic pending message.
- Lesson: File Provider creation must be tested as creation, not inferred from local `NSFileCoordinator` behavior. A durable queue is a recovery mechanism, not permission to erase the underlying failure or the user's content.

### 257. Resilient iOS pending-note replay
- Problem: A newly created note could be durably written but still be reported as pending when File Provider metadata or queue cleanup was not immediately available; the note then stayed absent from the current list and its retained queue entry could show a replay failure at launch.
- Fix: Durable note writing now returns a deterministic in-memory list projection without a second filesystem metadata read. Successful captures and replays publish that projection immediately, while a transient queue-cleanup failure leaves only an idempotent retry instead of reclassifying the completed note write as failed.
- Lesson: Cloud-backed persistence, presentation projection, and recovery-journal cleanup are separate success boundaries; a delay in either secondary boundary must not hide a note that is already durable.

### 256. Immediate iOS note creation and deletable Inbox folders
- Problem: A successfully created iOS note could remain absent from the current list until a later filesystem refresh, folder-scoped capture could silently save into the configured default folder, and the merged `000-inbox` entry hid its backing folders and therefore offered no durable delete path.
- Fix: Successful capture now publishes the created Markdown file into the active library projection before the full refresh, while preserving the folder from which capture was opened. The Notes page initially presents 40 entries and appends bounded pages as its loading footer reaches the viewport. The merged Inbox page exposes a confirmed folder deletion action that removes every backing Inbox-named folder, moves their Markdown notes to Recently Deleted, preserves `Inbox.md` quick notes, and records the deletion so initialization does not recreate the folder.
- Lesson: A durable write needs an immediate local projection as well as eventual rescan reconciliation, long lists should grow with the reader's scroll instead of rendering every row up front, and a virtual merged folder must expose lifecycle actions for all physical folders it represents.

### 255. Instant macOS library restoration and release-committed sidebar feedback
- Problem: Relaunching the macOS library still showed an empty editor while the selected iCloud note downloaded, and source rows changed selection color during mouse-down before the click had committed.
- Fix: The library keeps one bounded local snapshot of the last successfully loaded document, restores it synchronously for the first frame, and validates the real Markdown file in the background. Source rows now preserve the prior selection appearance throughout mouse-down and switch color and content only after mouse-up commits the selection.
- Lesson: A cloud-backed app needs a small local presentation snapshot for an immediate first frame, and selection visuals should follow the committed interaction state rather than the transient AppKit selection preview.

### 254. Unified macOS library title and body editor
- Problem: The macOS library used an independent single-line title field whose intrinsic layout could stretch the home window for long titles and split one note into separate editing regions.
- Fix: The library now presents one continuous editor, automatically styles the first line as the note title, returns subsequent lines to body formatting, and parses the unified document back into the existing title/body storage contract. Long titles wrap within the editor without changing the library window width.
- Lesson: A title can remain a storage and presentation semantic without becoming a separate layout-owning control.

### 253. Corrected iOS folder, capture, and preview behavior
- Problem: A heading disclosure affordance was added without product intent, the folder drawer lost its hierarchy, its selection semantics and top material landed on the wrong surfaces, new captures exposed internal IDs and timestamps, and native preview selection handles disappeared.
- Fix: Headings remain presentation-only; the recursive folder drawer is restored while folder taps filter the existing home timeline. The top chrome keeps the adaptive canvas color and uses the native soft scroll-edge blur, so content progressively loses focus without a white opacity gradient or an extra compositing layer; only the active surface renders that blur. The drawer keeps one Folders title, centers it within the revealed panel, and moves Settings into the Library card. Independent captures use readable collision-safe names and clean Markdown without hidden write markers or timestamp headings, unchanged autosaved new notes still finalize on edit exit, native selection spans rendered paragraphs and list markers, and appearance can follow the system or stay explicitly light or dark.
- Lesson: Navigation structure, content projection, storage metadata, and selection interaction are separate contracts; changing one must not silently reshape or expose another.

### 252. Unified macOS Quick Capture editor
- Problem: Quick Capture split a note into separate title and body fields, while its visually raised tag button synchronously scanned the note library and could stall the entire panel.
- Fix: Quick Capture now opens directly in one native editor, derives the saved title from the first sentence while preserving that sentence in the body, and losslessly folds legacy title/body drafts into the unified content. The tag button and its blocking entry point are removed; Inbox, cancel, and save share one 28-point footer centerline with restrained opacity/scale press feedback.
- Lesson: Capture should keep one uninterrupted writing surface, and a secondary action that requires library-scale work should not occupy the critical save path when inline Markdown already provides the same semantics.

### 251. Cancelable bounded macOS library search
- Problem: Canceling a cold or warm search stopped result publication but did not stop the detached index work, so old queries could keep scanning, parsing, and holding the shared build lock while the latest query waited; matching also built snippets and sorted every hit before applying the visible limit.
- Fix: Search cancellation now propagates through lock acquisition, directory enumeration, index refresh, file reads, matching, and scoped queries. Ranking retains only the exact top results, snippets are built only for those results, trash search parses each candidate once, unresolved iCloud items and malformed or oversized Markdown fail softly, and the persistent JSON cache has a hard size ceiling.
- Lesson: Latest-query-wins requires canceling the underlying synchronous work, not only rejecting stale completion callbacks, and every cache or result limit must bound the work performed before the limit is applied.

### 250. Independent iOS capture, playable audio, and unified black glass
- Problem: Quick capture destinations were existing Markdown files, so choosing one appended into user content and `Inbox.md` absorbed new notes; successful writes could remain absent from the home projection. Audio attachments lacked an explicit non-overwriting local save, while the gray-blue visual shell and parallax drawer conflicted with the intended native glass hierarchy.
- Fix: Capture now chooses a folder and creates a uniquely named independent note, migrates recovered legacy file targets to their parent folder, invalidates file-store caches, and advances the library revision after every applied snapshot. Audio attachments play in-app with visible failures and save into the Files-visible `Saved Audio` directory using collision-safe names. The iOS shell now uses a true-black canvas, native glass cards and editor toolbar, consistent scale press feedback, full-width finger-tracked drawer translation, vertical-scroll-compatible gesture arbitration, landscape support, and completion-only haptics.
- Lesson: A destination picker must model the ownership unit it creates, durable writes and UI projections need one revision contract, and glass, gesture, and feedback behavior should be shared system-wide rather than patched per control.

### 249. Unified iOS quick capture and reversible folder gestures
- Problem: Quick Note had regressed to a second editor while Quick Recording used the capture composer, the latest drawer changes weakened diagonal swipe recognition and made closing look like an overlay fade, and recording controls retained opaque emphasis without complete state feedback.
- Fix: Both bottom-bar entries now open the same capture composer and record button; Quick Recording alone auto-starts audio. The verified document date-and-time presentation remains tied to the file timestamp and scrolls with the body. Folder gestures once again move the home surface in opposite finger-tracked directions, settle with the validated spring, and emit a light haptic only after a current completed transition. Voice emphasis and audio status surfaces are transparent, with 44-point entry targets and explicit recording or permission-failure accessibility values.
- Lesson: Entry points may select different initial state without owning different UI, and gesture feedback must be derived from the rendered transition rather than pre-empting it.

### 248. Direct iOS voice capture and responsive library shell
- Problem: Quick Capture had no direct voice entry, recording and transcription could outlive a dismissed sheet, the folder drawer displaced the note timeline, and cold folder preparation plus duplicate scene refreshes delayed interaction.
- Fix: The Notes-style bottom bar now keeps Search, Voice, and New Note as separate actions; voice entry opens an explicit recording state machine that preserves audio before optional transcription and invalidates stale sessions. The folder directory is now an overlay drawer with deliberate axis locking, immediate commit haptics, RTL and Reduce Motion behavior, while folder preparation runs on the file-store actor and scene refreshes coalesce behind the initial index.
- Lesson: Capture must make the durable attachment independent from best-effort transcription, and navigation or launch work should preserve one responsive visual surface while asynchronous state catches up.

### 247. Conflict-safe note and recovery writes
- Problem: A macOS autosave could replace an externally edited note, unreadable files could be rewritten from an empty fallback, and iOS recovery could discard staged data or quarantine a healthy queue after transient I/O failures.
- Fix: macOS saves now compare the exact loaded source inside file coordination and preserve local edits as a named conflict copy; in-place updates fail closed on unreadable or missing sources. iOS queue loading now shares the coordinated mutation path and quarantines only validated corruption, while interrupted permanent-delete recovery refuses different-content collisions.
- Lesson: Recovery code must distinguish confirmed corruption from temporary access failure, and concurrent writers must preserve both versions whenever source identity changes.

### 246. Stable iOS Notes interactions
- Problem: The directory drawer hitched at the end of its spring, library setup created an undeletable Daily note without user input, and the reader timestamp stayed pinned while note content scrolled.
- Fix: Drawer presentation now follows one continuous reveal model and emits haptics only after the visual animation is removed; the Daily product feature, automatic folder/file creation, capture destination, shortcut, special presentation, and protection rules are removed while any existing `Daily/` content remains untouched as ordinary user files; reader metadata now scrolls with the note.
- Lesson: Optional capture concepts must not enter the library contract without explicit product intent, and animation completion feedback must follow the rendered transition rather than its logical state change.

### 245. Scan-free macOS folder deletion
- Problem: Deleting a folder synchronously enumerated every Markdown file after moving it to trash, then descendant and root-change file events could repeat folder and library refresh work.
- Fix: Folder deletion now records one directory-level restore mapping, projects known notes from the in-memory snapshot, and suppresses expected descendant and root-change events while preserving unconditional rescans for dropped or invalid event streams.
- Lesson: A whole-directory move should preserve recovery at directory granularity and reconcile from existing projections instead of replaying the same mutation through filesystem monitoring.

### 244. Incremental macOS editor refresh
- Problem: Recent search-link and background-save changes could hold an index lock across filesystem I/O, rescan the whole library after one edit, hash the full note around every save, rebuild the full note list, and repeatedly inspect an unbounded paragraph while typing.
- Fix: Search-index state updates now use a short non-I/O lock, clean readers bypass full validation, saved paths refresh incrementally, and routine iCloud-backed saves remove the obsolete revision/conflict layer. Existing-note saves replace only affected list rows, refresh only current outgoing links and structurally changed source counts, while automatic links run at token boundaries over bounded fragments and source navigation relies on file events instead of unconditional full-library rescans.
- Lesson: Background work still causes visible stalls when its coordination lock, completion reconciliation, or per-keystroke preprocessing scales with the whole library or document.

### 243. Serialized background library autosave
- Problem: Library autosave hashed the current disk revision and performed transactional note writes on the main thread, so large notes or slow volumes could pause editing.
- Fix: The main thread now captures one stable Markdown snapshot, while revision validation and disk persistence run on a serial utility queue; explicit save, navigation, and close drain completed writes before continuing, and newer editor revisions remain dirty.
- Lesson: Background autosave needs a completion barrier and revision-aware UI reconciliation, not only an asynchronous write call.

### 242. Explicit Inbox semantics and event-driven search refresh
- Problem: Notes whose titles merely contained “Inbox” polluted Inbox results and counts, while equal-size external rewrites with restored timestamps could reuse stale search entries.
- Fix: Inbox membership now uses only the configured Inbox directory or an exact `Inbox.md` filename; filesystem events mark changed paths dirty (or force a full refresh after dropped events), and body occurrence scoring no longer allocates split arrays.
- Lesson: Classification needs an explicit identity contract, and a cache must accept authoritative change events instead of trusting lossy metadata signatures.

### 241. Safe cross-directory attachment relocation
- Problem: Moving one note to another directory left its relative image and file references pointing at the old folder, so previews and attachment actions silently broke.
- Fix: Cross-directory note updates and library moves now copy referenced files from the source `Attachments` tree, preserve its subdirectory structure, resolve filename collisions, rewrite Markdown paths, retain shared source files, and clean copied files if the note commit fails.
- Lesson: A note and its relative attachments form one relocation transaction, but source attachments cannot be deleted until sharing is proven absent.

### 240. Lossless managed Front Matter updates
- Problem: Saving a note rebuilt YAML Front Matter from only `tags`, deleting unknown keys, nested values, comments, and ordering.
- Fix: Existing Front Matter is now retained line-for-line outside the managed `tags` block; block and inline tag forms are read, while tag edits replace or remove only that field.
- Lesson: A Markdown editor that owns one metadata key must treat every other Front Matter byte as user data, not as disposable serialization detail.

### 239. Transactional extension-preserving note updates
- Problem: Renaming or moving an existing note moved the source before writing new content, so a write failure could leave a partial commit; managed `.markdown` and `.txt` files also silently became `.md`.
- Fix: Updates now preserve the source extension, fully stage content in the destination directory, commit the destination before removing the source, and remove the committed destination again if the final source removal fails.
- Lesson: A filesystem rename plus content rewrite is one transaction: validate and stage all fallible content work before changing the source-of-truth path.

### 238. Visible and recoverable library save status
- Problem: Successful saves collapsed back to a bare modification date, while autosave failures relied on a short label and beep without a discoverable recovery path.
- Fix: The editor status now distinguishes saving, saved, conflict, and failure states with semantic color, exposes the same value to accessibility, announces consequential transitions, and points conflict or failure states to Command-S recovery.
- Lesson: Autosave is trustworthy only when users can distinguish progress from completion and can discover how to recover without leaving the editor.

### 237. Coalesced background draft persistence
- Problem: Quick Capture and floating-note autosave encoded JSON and performed atomic disk writes on the main thread after every debounce interval.
- Fix: Draft autosave now serializes disk operations on a utility queue, replaces queued stale snapshots with the newest revision, and synchronously drains the queue before close or termination writes the latest editor state.
- Lesson: Background autosave needs both latest-wins coalescing and a synchronous final barrier; moving writes alone can let an older task overwrite the close-time snapshot.

### 236. Indexed and batched thumbnail refreshes
- Problem: Every completed library thumbnail decode scanned all list rows and gallery items, then reloaded the UI once per image.
- Fix: List and gallery projections now maintain thumbnail-path reverse indexes, and decode completions coalesce their indexed row and item refreshes into one main-queue batch.
- Lesson: Background decoding still needs an indexed, frame-batched completion path or large libraries pay repeated main-thread traversal and layout costs.

### 235. Centralized Simplified Chinese library vocabulary
- Problem: The first copy pass left date groups such as Pinned, Today, and Previous 7 Days in English and kept related Chinese strings scattered across controllers.
- Fix: A focused library vocabulary now supplies navigation, search, counts, empty states, date groups, and placeholders; list and editor dates use an explicit Simplified Chinese locale and format.
- Lesson: A localization pass is complete only when generated grouping and formatter output use the same locale as static controls.

### 234. Revision-aware rich-image thumbnail cache
- Problem: Rich-editor images were decoded off the main thread but every attachment and reopened window still repeated the same ImageIO work.
- Fix: The bounded background decoder now reuses downsampled images by standardized path, modification time, file size, and target pixel budget, while file revisions automatically select a fresh cache entry.
- Lesson: Moving expensive work off the main thread fixes responsiveness; revision-aware bounded reuse is still required to fix repeated CPU and memory cost.

### 233. Undoable and keyboard-accessible image sizing
- Problem: Image-edge dragging persisted only at mouse-up but still could not be undone as one action, and image sizing had no discoverable keyboard or VoiceOver alternative.
- Fix: Each completed drag now registers one Undo/Redo operation, image context menus expose fit, percentage, original-size, and reset commands, and focused images provide accessibility actions plus a spoken width value.
- Lesson: A pointer gesture is incomplete until the same state change is reversible and available through the responder chain and accessibility APIs.

### 232. Guarded draft close and application termination
- Problem: Quick Capture and floating-note windows attempted a final draft write only after closing had already committed, swallowed failures with a beep, and application termination did not aggregate draft persistence results.
- Fix: Draft persistence now reports errors, clears dirty state only after success, blocks window close and app termination when a draft cannot be saved, preserves the editor, shows an actionable error, and prevents floating-note transitions after a failed draft flush.
- Lesson: Every editable window needs a preflight persistence boundary; cleanup callbacks are too late to protect in-memory work.

### 231. Consistent Chinese library states
- Problem: The macOS library mixed English source names, search controls, counters, empty states, date labels, and note placeholders into an otherwise Chinese interface.
- Fix: User-visible library navigation and transient states now use one Chinese vocabulary across the sidebar, toolbar search, list and gallery projections, Recently Deleted, accessibility labels, and result counters.
- Lesson: Localization consistency includes loading, empty, accessibility, and metadata text—not only primary buttons and menus.

### 230. Non-blocking rich-editor image decoding
- Problem: Rendering a note decoded every local image synchronously on the main thread, so opening a note with large or multiple images could stall editing and window interaction.
- Fix: The rich editor now reads only lightweight image dimensions while building the document, displays a correctly sized placeholder, and decodes a bounded thumbnail off the main thread when the attachment is first drawn.
- Lesson: Rich document construction should establish layout from metadata and defer expensive media decoding until display, with the decoded pixel budget capped to the UI's actual needs.

### 229. Lossless Markdown tables and parenthesized links
- Problem: Opening and saving a supported Markdown table could split escaped pipes into extra columns and discard column alignment, while links or local attachments with balanced parentheses were truncated at the first closing parenthesis.
- Fix: Table parsing now tokenizes escaped pipes and backslashes, stores each separator alignment with the native table cells, and restores it during serialization. Inline links, images, and file attachments now locate their destination with escape-aware balanced-parenthesis parsing.
- Lesson: A rich Markdown view must round-trip every syntax form it claims to support; parsing and serialization need the same escaping and delimiter model.

### 228. Transactional window-position reset
- Problem: “重置窗口位置” erased stored layouts immediately even though the settings window presented Save and Cancel, so cancelling still lost the user's window arrangement.
- Fix: Reset is now staged as a pending preference, the button confirms “保存后重置”, Save applies it after validated settings, and Cancel clears the intent without touching stored frames.
- Lesson: Every action inside a Save/Cancel settings window must share the same commit boundary unless it is explicitly presented and confirmed as an immediate operation.

### 227. Debounced background macOS search
- Problem: The global search window and floating-note browser rebuilt and ranked the full search set synchronously on the main thread after every keystroke, causing input stalls and repeated filesystem signature validation in large libraries.
- Fix: Both search surfaces now share a 150 ms debounced, cancellable background search controller that reuses one search session, ignores stale generations, and publishes only the latest results on the main actor. Result limits remain bounded, selection is preserved, and the UI exposes an in-progress state.
- Lesson: Search typing should schedule immutable query work rather than perform it; generation-checked background results keep interaction responsive without allowing an older query to overwrite newer input.

### 226. Complete large-library snapshots
- Problem: The macOS library discarded every note after the 10,000th indexed entry before building source counts and list projections, making older notes and their folder or tag counts silently unreachable.
- Fix: The library snapshot now retains all already-indexed note results for accurate counts and global top-240 projections, while the rendered list remains bounded and virtualized. A 10,001-note regression covers oldest-note title reachability and exact folder and tag counts.
- Lesson: A bounded visible projection must not be implemented by truncating its source of truth; retain the full lightweight index and bound only the rows prepared for presentation.

### 225. Resilient macOS library file monitoring
- Problem: The live library monitor recognized only `.md` files even though the store also loads `.markdown` and `.txt`, and dropped or invalidated FSEvents could be ignored unless they were also marked as directory events.
- Fix: The monitor now recognizes every supported note extension, treats must-scan, user-dropped, kernel-dropped, wrapped-ID, and root-change flags as unconditional full-rescan signals, and never suppresses those recovery events as internal writes.
- Lesson: Incremental filesystem monitoring needs an explicit loss-recovery path; overflow signals describe an invalid event history, not an ordinary item change that can be filtered by path.

### 224. Complete Recently Deleted search
- Problem: Recently Deleted applied its 240-result limit before checking titles, bodies, and tags, so an older matching note could appear to be missing even though it was still recoverable.
- Fix: Trash search now scans candidates in their existing order until it collects the requested number of actual matches, preserves corrupt-file title fallback, and stops promptly when the result limit is reached or the background task is cancelled.
- Lesson: Recovery search must limit matched results rather than the input prefix; correctness matters most when users are trying to locate data they may otherwise assume is lost.

### 223. Keyboard-first floating note search
- Problem: The floating note browser required pointer interaction to choose a result, lost its selection when refreshed, and requested an unbounded candidate list even though only a handful of rows are visible.
- Fix: Search now selects and visibly identifies the first result, supports Up/Down navigation, Return to open, and Escape to close while focus stays in the search field, preserves the selected note across refreshes, exposes selection to accessibility, and bounds search candidates to 100 while retaining all already-open windows.
- Lesson: Compact search panels need one stable selection model shared by keyboard, pointer, refresh, and accessibility; bounding invisible candidates reduces work without hiding active state.

### 222. Reliable external Markdown opening and attachment management
- Problem: Opening a Markdown file outside the configured library during initial library hydration could leave the editor showing an empty loading shell, while attachments were stored beside notes but had no library-wide view for finding missing links or unused files.
- Fix: External Markdown opening now cancels stale initial loading and applies the requested document directly. A new attachment manager scans configured library folders, groups files as referenced, unreferenced, or missing, shows size and reference counts, supports Quick Look, Finder reveal, and opening a referencing note, and only allows confirmed deletion of existing unreferenced files by moving them to the Trash.
- Lesson: Explicit file-open requests must outrank background hydration, and attachment cleanup needs reference-aware inventory plus recoverable deletion rather than implicit filesystem removal.

### 221. Conflict-safe macOS library saves
- Problem: An external editor or synced device could change the open Markdown file after Mudsnote loaded it, while autosave, note switching, or window closing could still overwrite that disk version or leave the list selection out of sync with the editor.
- Fix: The macOS library now records a content revision for the loaded file, refuses to overwrite a changed or unverifiable disk version, keeps local edits and the original selection on cancellation, blocks closing after unresolved save failures, and offers native choices to reload the disk version or preserve local work as a conflict copy.
- Lesson: A file-backed editor needs an explicit compare-before-write and leave-document contract; filesystem event suppression alone cannot prove that a later write is safe.

### 220. Live and stable macOS image resizing
- Problem: Dragging an inserted image edge selected the attachment, persisted every intermediate width, and let AppKit repeatedly restore the text cursor during layout, so the image lagged behind the pointer while the cursor and selection visuals flickered.
- Fix: Image resizing now redraws each drag position synchronously, keeps the horizontal resize cursor for the complete gesture, avoids selecting the attachment, and persists only the final width on mouse-up.
- Lesson: Interactive resizing needs separate transient and durable state; the drag loop should own rendering and cursor feedback while persistence waits for gesture completion.

### 219. Direct edge resizing for inserted macOS images
- Problem: Images inserted into macOS notes rendered at one fixed fitted size, so reviewing a detail or reclaiming editor space required changing the source image instead of adjusting its presentation.
- Fix: Hovering either vertical image edge now exposes horizontal resizing, and dragging that edge resizes the image proportionally within safe bounds. The chosen width survives reopening the note without rewriting its Markdown or original attachment file.
- Lesson: Local presentation preferences can stay platform-specific while the portable Markdown and attachment bytes remain the durable cross-platform note contract.

### 218. Direct macOS folder actions and stable note snapshots
- Problem: Folder context menus could rename or delete nested folders but not move them, deletion required an extra confirmation despite remaining recoverable from Recently Deleted, and a transient filesystem scan could briefly replace an existing note list with `0 notes`.
- Fix: Nested-folder context menus now offer valid destination folders while excluding the folder itself, its descendants, and the current parent. Folder deletion runs immediately and retains the existing recoverable trash behavior. Note snapshot refreshes confirm any disk scan that unexpectedly drops known notes before publishing it to the sidebar and list.
- Lesson: Filesystem-backed navigation should reuse one move contract across drag and menus, and a single lossy scan must not become visible state when cloud synchronization or atomic replacement can make directory enumeration momentarily incomplete.

### 217. Finger-tracking iOS folder drawer
- Problem: Opening or closing the folder drawer required a noticeable initial drag distance, and its first revealed frame also had to construct the drawer hierarchy, making the motion feel detached from the finger.
- Fix: The edge gesture now mounts and starts tracking as soon as the finger touches down, the open drawer recognizes closing movement after 6 points, drag offsets apply with animations disabled, and the drawer unmounts only after a cancelled or completed close settles.
- Lesson: An interactive drawer should reserve animation for release settling; gesture frames need a just-in-time warm hierarchy without leaving an offscreen scroll view attached to the navigation container.

### 216. Consistent light iOS drawer completion feedback
- Problem: Tapping outside the open folder drawer animated it closed without tactile confirmation, while swipe transitions used a stronger impact than the intended light completion cue.
- Fix: Swipe transitions now use a light UIKit impact, and outside-tap dismissal prepares the same feedback before closing but fires it only after the close animation completes.
- Lesson: Every successful drawer transition should share one feedback timing contract regardless of whether it starts from a drag or a backdrop tap.

### 215. Hidden empty backlink section
- Problem: Notes without incoming or outgoing links still reserved editor space for an empty 双链关系 section.
- Fix: The backlink section now disappears completely when both relation groups are empty and returns automatically when either group contains a note.
- Lesson: Relationship UI should consume editor space only when it has navigable information to show.

### 214. In-app local Markdown links and visible backlinks
- Problem: Command-clicking a Markdown link to a local file could reinterpret its filesystem path as a web address and open a browser, while the library offered no way to see which notes linked to or from the current note.
- Fix: Local `file://`, absolute, and relative Markdown destinations now resolve against the current note and open inside the Mudsnote library. The editor also shows a compact 双链关系 section with incoming and outgoing linked notes, including an overflow menu for larger graphs.
- Lesson: Local link navigation and backlink indexing must share one path resolver so the relationship shown in the UI always matches the destination opened by the editor.

### 213. Smooth iOS folder drawer haptic timing
- Problem: Triggering the physical impact in the same main-thread callback that committed the folder drawer spring could delay its first animation frame and make the open or close motion feel uneven.
- Fix: Drawer state changes now run their spring independently and fire the prepared physical impact from the animation completion, while cancelled swipes reset without feedback.
- Lesson: UIKit haptic delivery should not share the animation-start frame with a SwiftUI state transition when the motion itself is the primary feedback.

### 212. Reversible iOS folder drawer gesture
- Problem: The iOS folder drawer could open from the left edge, but its scroll and row-drag gestures could prevent the reverse left swipe from closing it, and successful drawer transitions had no tactile confirmation.
- Fix: The open drawer now gives its horizontal close gesture priority over its contents, accepts the same gesture from the backdrop, and uses a prewarmed UIKit impact generator for one physical medium haptic only after a swipe actually changes the drawer between open and closed.
- Lesson: A reversible drawer gesture must own horizontal intent across interactive descendants while reserving feedback for completed state transitions.

### 211. Reliable macOS preview, links, transient panels, and inactive chrome
- Problem: Moving an outside preview into the library could retain its missing original-path projection, typed web URLs were not reliably decorated after the live edit callback, the floating-window manager could reopen instead of dismissing, and the source scroller plus text-based `Aa` control did not match adjacent native inactive chrome.
- Fix: External projections now prune missing paths and leave preview state when moved under a registered root. Automatic-link decoration runs after AppKit commits text changes. The floating manager toggles from its anchor and monitors outside clicks while respecting that anchor. The source scroller no longer overlaps the split divider, and `Aa` explicitly follows key-window focus tinting.
- Lesson: Temporary projections and panels need lifecycle reconciliation against real filesystem and event state; native image controls and text controls also require separate inactive-state treatment even when they share one toolbar.

### 210. Explicit macOS library and preview folders
- Problem: The macOS source list recreated a synthetic “All iCloud” folder whenever more than one library root existed or an outside Markdown file was previewed, obscuring which folders were actually registered.
- Fix: The source list now contains only registered library folders and the real parent folders of outside files currently projected for preview. Opening an outside file selects that parent folder directly, while temporary preview folders expose only a safe Finder reveal action.
- Lesson: A folder source list should represent concrete filesystem ownership; aggregate scopes can remain search behavior without masquerading as another directory.

### 209. Consistent macOS library dragging and editor commands
- Problem: New notes did not enter the list until their first save, folder and note drops shared misleading between-row feedback, external items could not be dragged into the library, and the main and floating editors exposed different selection, slash-command, indentation, link, and popup-dismissal behavior.
- Fix: New macOS notes now persist and animate into the list immediately. Folder rows can be reordered or moved under another folder, external Markdown and folders can be copied or registered by drag, and note drops are constrained to real folder targets. Both editors now share multi-line Tab/Shift-Tab indentation, automatic plain-link detection with Command-click opening, and selection formatting; the library editor also exposes formatting slash commands, while the floating-note manager closes when it loses focus. The existing setting for descendant-inclusive versus direct-folder-only notes remains the single source of folder-scope behavior.
- Lesson: Shared text views still drift when controllers install different capabilities, and drag feedback is only useful when every shown insertion target maps to a durable filesystem or ordering operation.

### 208. User-owned multi-window floating notes
- Problem: The floating-note manager was sized around a five-result browser, showed a count, info icon, and global close action, replaced the current editor when choosing another note, and reused one saved frame so multiple windows could overlap exactly; an unnamed floating window also had no independent management identity.
- Fix: The compact manager now lists every open floating window by stable window ID with its own close button, uses search only to explicitly add more notes, removes the count and window cap, and lets every floating window open the same shared state. New windows prefer a separate on-screen frame, and the panel uses a narrower adaptive height with scrolling for larger sets.
- Lesson: Multi-window management must model windows rather than search results or file paths; creation, activation, placement, and removal should remain explicit user actions backed by one shared owner.

### 207. Smoother note changes and folder-scoped browsing
- Problem: Creating or deleting a macOS note changed the list abruptly, the floating-note formatting highlight touched the footer edge, Shift-Return still looked like a separate paragraph, and folder selection always included every descendant note.
- Fix: Note insertions and deletions now use bounded native list transitions with a reduced-motion fallback, floating-note toolbar highlights sit inside the footer, and Shift-Return round-trips as a Markdown hard line break rendered within one short-spaced paragraph. Settings now offers either descendant-inclusive browsing or notes stored directly in the selected folder, with matching list, search, and folder counts.
- Lesson: Local-first UI polish must survive persistence and every projection: motion needs stable row identities, soft line layout needs a portable Markdown representation, and folder scope must agree across browsing, search, and counts.

### 206. Arrow cursor through the complete format-button click
- Problem: The selection toolbar declared an arrow cursor while hovering, but applying a format returned first-responder handling to the text editor during the button's mouse-down lifecycle, so the pointer still changed to an I-beam after the action.
- Fix: Format buttons now restore the arrow after dispatching their command and again after the real mouse-down completes. A deferred guard reapplies it after toolbar-state refresh only when the pointer is still inside that button, while cursor-update and mouse-move events keep the same ownership.
- Lesson: A cursor rect is not enough when a control action changes the first responder; cursor ownership must survive the complete click and deferred refresh lifecycle without overriding the destination after the pointer leaves.

### 205. Clean formatting removal and stable selection-toolbar cursor
- Problem: Removing paragraph selection formatting could leave a thin blue underline behind, and applying an option from the floating selection toolbar changed the pointer under that toolbar from the normal arrow to an I-beam.
- Fix: Underline and strikethrough removal now clears their companion color attributes, refreshes typing attributes, and invalidates the affected glyph display. The selection toolbar updates its existing buttons in place and explicitly owns an arrow cursor instead of recreating the hovered button over the text editor.
- Lesson: Removing rich-text decoration requires clearing the complete attribute family and repainting its glyph range; transient controls should preserve their identity and cursor region while refreshing applied state.

### 204. Editable links from the link button
- Problem: Pressing the library editor's Link button while the selection was already inside a link opened an empty Add Link sheet, forcing the destination to be entered again and risking a duplicate link.
- Fix: The Link button now recognizes a caret or selection contained within one existing link, opens the Edit Link sheet with its current destination and name, and updates that link in place on confirmation. Unlinked selections retain the existing Add Link behavior.
- Lesson: Insert-format commands should inspect the semantic content at the current selection and become edit commands when that content already exists.

### 203. Reliable post-merge verification
- Problem: GitHub does not start a new `push` workflow for a merge performed by the repository `GITHUB_TOKEN`, so automatic PRs could pass merge-candidate CI without actually exercising the documented post-merge `main` check.
- Fix: The trusted auto-merge workflow now passes the PR Manifest platform into an explicit `ci.yml` dispatch on `main` immediately after Squash Merge. The merge candidate still receives the single `full` pass; post-merge runs the affected platform's lighter `pr` smoke. The shared Devflow template has contract tests for the ordering and inputs.
- Lesson: Post-merge verification must be explicit and scoped; relying on token side effects can skip it, while blindly repeating the full matrix wastes time.

### 202. Automatic evidence-backed delivery
- Problem: Draft-by-default delivery and moving per-platform baseline SHAs kept accepted work outside `main`, then added repeated context loading, Git archaeology, overlap decisions, and duplicate validation to compensate.
- Fix: Replaced daily baseline markers with latest `origin/main`, Ready PRs carrying a Devflow v2 evidence manifest, one full merge-candidate CI pass, default-branch event-driven Squash Merge for reversible product work, explicit hard stops for external/control-plane risk, and a tested Revert PR command. Legacy PRs remain manual.
- Lesson: Importance should control reporting, not approval. Stable automation comes from objective acceptance, a current merge candidate, independent policy checks, and a real rollback path—not from another moving acceptance marker.

### 201. Guarded platform verified baselines
- Problem: An accepted macOS or iOS UI could remain in an unmerged Draft PR while the next task started mechanically from `main`, allowing internally green CI to ship a visually older baseline and forcing expensive Git archaeology, conflict repair, and repeated validation.
- Fix: Added independent machine-readable macOS and iOS verified baselines. Platform Devflow tasks now declare `--track macos` or `--track ios`, prove the matching baseline is an ancestor, and stop when another open PR touches that platform's configured high-coupling files unless the stacked/combined baseline is explicitly reviewed. Repository verification validates both contracts.
- Lesson: Git synchronization and product acceptance are different facts. A new task must prove both that its branch is current and that it contains the latest accepted product state before implementation begins.
- Superseded by iteration 202: the fixed marker files and `--track` startup gate were removed after the complete workflow review.

### 200. Clear library settings, local Codex, and persistent formatting controls
- Problem: Settings conflated the default new-note destination with vaguely named “managed folders”, the AI pane still required a separate local-model service, the selection-format panel lacked hover/applied feedback and disappeared after every action, and rich-format/undo shortcuts stopped reaching the library editor.
- Fix: Settings now separates a directly changeable default folder from registered library folders and explains that registration never moves files. AI commands use the signed-in local Codex runtime through ephemeral read-only executions, with automatic detection and optional executable selection; the former local-model provider and its URL/model controls are removed. Selection buttons show hover and applied backgrounds, refresh in place after formatting, and retain editor focus. The editor now handles rich-format and undo/redo key equivalents directly while still dismissing the panel for ordinary editing.
- Lesson: Preferences should describe durable user choices, not implementation plumbing; transient editor chrome must preserve both responder ownership and command continuity, while local runtime integration should inherit an existing authenticated tool with the narrowest filesystem permissions.

### 199. Stable caret across autosave and file refresh
- Problem: After autosave cleared the dirty flag, a delayed cache validation or file-system event could reload the selected note through the blank loading shell, repainting the page and resetting the caret to the beginning.
- Fix: Selected-note refreshes now load without clearing the editor, preserve the current selection, and skip text-storage replacement when disk and editor Markdown are equivalent. Every local edit advances a content revision so asynchronous results started before that edit are discarded even after autosave. Tests cover external refresh selection preservation and the autosave-versus-stale-load race.
- Lesson: Dirty state is a save-state signal, not a sufficient concurrency token; asynchronous editor loads need a monotonic local-edit generation and must avoid no-op document replacement.

### 198. Non-blocking selection formatting panel
- Problem: The attempted menu-event replay did not intercept AppKit's tracking loop; pressing Delete while the automatic menu was open selected “Underline” through menu type-ahead instead of deleting text.
- Fix: Replaced the automatically shown tracking menu with a nonactivating icon panel while keeping the editor as first responder. Keyboard input now closes the panel before normal editor handling, so Delete removes the selection without activating a formatting item. Color and conversion choices remain available as explicit submenus.
- Lesson: An automatic editing affordance cannot use a modal menu-tracking loop when the first keystroke must remain owned by the text editor.

### 197. Undo in the concise editor context menu
- Problem: Formatting was undoable from the keyboard, but the intentionally reduced right-click menu did not expose Undo.
- Fix: Added an icon-backed Undo item using the standard macOS responder chain and Command-Z equivalent, ahead of Translate and the editing commands.
- Lesson: A compact editing menu should still expose recovery as a first-class action, especially when nearby formatting commands can change attributed content.

### 196. Selection menu yields to normal editing
- Problem: The automatic formatting menu could keep AppKit menu tracking active after selecting text, forcing users to dismiss it before Backspace, typing, navigation, or keyboard editing shortcuts worked.
- Fix: Keyboard events now cancel selection-menu tracking and are replayed directly to the editor after it regains first-responder status; Escape dismisses without editing.
- Lesson: A selection affordance must remain transient and subordinate to the text editor, including preserving the first editing keystroke that dismisses it.

### 195. Undoable formatting and Markdown source toggle
- Problem: Command-Z did not reverse formatting applied by the selection menu or editor shortcuts, selection/search repaint made the page and caret flash more often, and attachment insertion occupied a primary toolbar slot while Markdown source was inaccessible.
- Fix: Library formatting now records undo/redo snapshots with selection restoration. Selection menus open only for newly changed selections, and search-highlight repaint is debounced and coalesced. The right-click menu gains an icon-backed Insert submenu for tables, links, and attachments, while the former attachment toolbar button toggles between rendered content and editable Markdown source.
- Lesson: Rich-text mutations need to participate explicitly in the editor undo chain, and transient presentation work should be scheduled away from each keystroke; primary toolbar space is better used for switching editing representations than duplicating contextual insertion commands.

### 194. Focused macOS editor context menus and stable editing paint
- Problem: Right-clicking blank space after text on a non-final line could highlight the whole line, the native text menu was crowded with unrelated system commands, selected text lacked direct everyday formatting and paragraph conversion actions, and active-search editing could visibly flash while highlights were removed and reapplied.
- Fix: Added trailing-line whitespace hit testing that preserves the current selection and reduced the right-click menu to Translate, Cut, Copy, and Paste. Mouse selection now opens a separate icon-backed shortcut menu for bold, italic, underline, strikethrough, portable yellow highlight, and conversion to body/headings/lists/checklists. Search-highlight updates run as one text-storage transaction and preserve document highlights.
- Lesson: Rich-editor context menus should distinguish text hits from nearby layout whitespace, while transient presentation attributes must be updated atomically and kept separate from persisted document formatting.

### 193. Immediate iOS deletion and complete rendered Markdown
- Problem: A deleted note remained visible until a complete library rescan finished, long-press Copy in the half/full-screen reader did not show the native selected range, and block Markdown such as checkboxes and code fences was flattened into ordinary text even though gallery cards rendered checklist state correctly.
- Fix: Successful trash operations now remove affected notes from the in-memory list, folder, count, tag, conflict, and search projections before the background filesystem refresh. Both reader detents now share native text highlights, handles, and Copy behavior, plus semantic rendering for headings, checked and unchecked tasks, unordered and ordered lists, quotes, dividers, fenced code, tables, and existing inline styles.
- Lesson: A filesystem-backed app still needs immediate successful-operation projections, and a read-only Markdown surface must preserve block semantics as well as inline attribution.

### 192. Unified black Notes-style app icons
- Problem: The macOS and iPhone apps used different dark note-card icons, so the product identity was inconsistent and did not match the requested Notes-like visual language.
- Fix: Rebuilt both icon families around one original black-header note motif: a near-black top band, warm white paper, and restrained gray rules. The macOS asset keeps platform-appropriate transparent padding and rounding, while the iPhone asset uses a full-bleed composition for the system mask; both remain reproducibly generated at every declared size.
- Lesson: Cross-platform branding should share a recognizable motif while respecting each platform's icon mask and optical scale; source-backed generators keep the small sizes and packaged artifacts aligned.

### 191. Faster iOS shell and native Notes home controls
- Problem: Cold launch held the entire interface behind a progress screen until every Markdown file was indexed, the home timeline did not expose the Notes-style view controls, and its drawer's always-mounted scroll view prevented the system navigation bar from collapsing the large title like Apple Notes.
- Fix: Folder access and pending-write recovery now reveal the home shell before the library actor completes its full scan, App Shortcut metadata refresh is deferred beyond the first visible frame, and the timeline displays an in-place loading state. The closed drawer no longer contributes a competing scroll view, so iOS 26 owns the large-title and note-count transition through `navigationSubtitle` plus the native hard scroll-edge effect. The home also persists card/list mode and uses a system `UIMenu` with selection, sort and group subtitles, date grouping, and the attachment destination.
- Lesson: Perceived launch performance comes from separating safe navigation readiness from expensive indexing, and navigation chrome stays most faithful when the system sees one unambiguous primary scroll view instead of a parallel offscreen scroller.

### 190. Concise iOS delete wording
- Problem: Destructive menus and confirmations described ordinary deletion as "Move to Recently Deleted," exposing storage mechanics instead of the user action.
- Fix: Note, multi-note, folder-note, and conflict-copy actions now use Delete wording throughout menus, confirmations, errors, and success feedback while retaining the recoverable Recently Deleted behavior.
- Lesson: A recoverable delete should be labeled by the user's intent; restoration details belong in the confirmation explanation and Recently Deleted destination.

### 189. Quiet iOS autosave feedback
- Problem: Every background autosave reused the explicit completion state, replacing the editor checkmark with a spinner and cycling the status label through Saving and Saved even though editing continued.
- Fix: Background autosave now keeps the stable checkmark and Saved label while preserving write serialization and failure reporting. Visible progress remains reserved for explicit completion saves, and a recovered failure may still return the status to Saved.
- Lesson: Durable background work should not borrow transient command feedback; autosave needs stable chrome unless the user must act on a failure.

### 188. Fixed reader metadata and opaque card-stream headers
- Problem: The swipe directory exposed an inert pull-to-refresh gesture, folder counts shifted horizontally depending on whether a row had a disclosure control, the reader timestamp scrolled away with the note, and home cards remained visible through the margins above pinned date headers.
- Fix: Removed refresh from the directory/home container, standardized a monospaced count column plus fixed trailing accessory column, moved read-only metadata outside the content scroll view, and extended each pinned time header across the full viewport while making the navigation-bar background opaque.
- Lesson: Persistent metadata and pinned grouping chrome must live outside scrolling/translucent content, and hierarchical rows need stable trailing layout slots regardless of disclosure state.

### 187. Leaner swipe directory with named utility section
- Problem: The directory duplicated its swipe gesture with a top-left sidebar button, exposed the backing folder name as a heading, mixed utility destinations with normal folders, and rebuilt the complete chronological projection throughout an interactive drag.
- Fix: Removed the sidebar button and backing-folder label, added a fixed Folders heading with a compact Settings button, and moved Attachments plus Recently Deleted into a separate Library section. The drawer keeps its backdrop mounted, uses an opaque composited surface with a tighter spring, scopes close gestures to the drawer, lazily builds its vertical content, and caches both the time-sorted home projection and smart-folder counts by library revision instead of rescanning notes on animation frames.
- Lesson: Smooth navigation depends as much on stable view identity and bounded recomputation as on the spring curve; navigation hierarchy and maintenance destinations should also remain visually distinct.

### 186. Scroll-only reader content with selectable read-only text
- Problem: Vertical gestures inside a half-height note could resize the sheet, tapping an expanded note silently entered editing, and the note-wide custom context menu prevented the native text copy menu from appearing.
- Fix: Reader sheets now prioritize content scrolling at both detents, leaving detent changes to the native top drag indicator. Half and full readers remain read-only unless opened through an explicit Edit action. Rendered Markdown enables native text selection and copying, while note-level actions move to the date label's context menu.
- Lesson: Reading, resizing, selection, and editing need separate gesture targets; overloading the content surface makes each interaction unpredictable.

### 185. Independently expandable directory hierarchy
- Problem: The swipe-out directory exposed only top-level folders, and its single row chevron made entering a folder and inspecting its descendants the same action.
- Fix: Folder rows now keep the main row as navigation while reserving the right-side chevron for animated inline expansion and collapse. Expanded descendants render recursively with increasing indentation, counts, lifecycle actions, and the same independent behavior at every depth.
- Lesson: Hierarchical navigation needs two explicit targets: the label enters the selected scope, while the disclosure control changes only the visible tree structure.

### 184. Chronological card home with swipe-out directory
- Problem: Launching into a folder index made note discovery one navigation step slower and treated the directory as the primary surface rather than the notes themselves.
- Fix: iOS now opens directly into a two-column card stream that mixes Markdown files and individual Inbox captures in descending timestamp order without duplicating the aggregate `Inbox.md`. A rightward drag reveals the complete folder directory from the left; the reverse drag or backdrop tap closes it, while the sidebar button provides an explicit equivalent action.
- Lesson: In a note-first mobile library, chronology is the default working surface and hierarchy is progressive navigation that should remain one gesture away.

### 183. Detailed card-style iOS note rows
- Problem: iOS note rows compressed the body preview beside the timestamp into a single line, making it difficult to recognize a note without opening it.
- Fix: List cards now allow two-line titles and show up to three lines of body text. Checklist notes instead expose their first two tasks, while open-task and attachment indicators remain visible in the metadata row. Folder-scoped lists continue to omit their redundant folder name.
- Lesson: A notes list should carry enough document shape to support recognition; time and status are metadata, while the content preview deserves its own vertical space.

### 182. Tap outside a half-sheet note to close it
- Problem: A note opened at the medium reading detent left the upper background visible, but tapping that empty region did nothing.
- Fix: While the reader is at the medium detent, its presentation background is interactive and a dedicated backdrop tap dismisses the note. The backdrop action is disabled once the reader expands or enters editing.
- Lesson: A partially presented reader should treat the exposed backdrop as an explicit, predictable dismissal surface.

### 181. Stable first autosave for new notes
- Problem: Typing the first paragraph of a new note triggered autosave, which immediately renamed `Untitled Note.md` from its content. Because the file path also identified the presented sheet, the rename recreated the editor; subsequent edits then saved from a stale document version and produced a conflict error.
- Fix: Background autosave now writes new-note content in place while preserving both the temporary path and `isNew` state. Filename finalization waits for the explicit editing confirmation, and a path-changing final save no longer replaces the identity of the currently presented sheet.
- Lesson: A document's persistent filename may change, but transient presentation identity must remain stable for the entire editing session.

### 180. New notes save to folders, not existing documents
- Problem: The New Note command opened the quick-capture composer, whose target menu appends content to an existing document. Presenting that menu as the note location made individual Markdown files appear selectable where only a save folder was expected.
- Fix: New Note now creates a standalone Markdown document directly in the current folder and immediately opens its editor. From the library root it creates at the library root; from a folder or folder-scoped note list it uses that folder. The existing quick-capture target behavior remains isolated from document creation.
- Lesson: An append destination and a new-document save location are different concepts and must not share the same entry point or picker.

### 179. Half-sheet reading, direct editing, and recoverable saves
- Problem: Opening a note jumped straight into a full-screen reader that could be edited immediately, list rows had no direct edit action, and choosing to keep a draft after an external-version conflict retained the stale save baseline so later save attempts could never succeed.
- Fix: A normal row tap now presents a medium read-only sheet with a visible drag handle; expanding it to the large detent unlocks tap-to-edit. Long press exposes Edit and opens directly in the large editor. Conflict recovery now preserves the current draft while rebasing its expected version on the latest saved note, allowing the next autosave or confirmation to complete safely.
- Lesson: Read and edit are distinct presentation intents, and conflict recovery must update both the visible draft and the version precondition used by the next write.

### 178. Animated folder editing and unified Notes-style rows
- Problem: Entering folder management replaced Edit with a static Done label, merged Inbox content still exposed two visibly different row designs, and folder note lists used plain list sections while redundantly repeating the current folder beneath every note.
- Fix: Edit now transitions in place to a checkmark with a native blur-replace animation. Markdown files and Inbox quick notes share the same title, timestamp, preview, attachment, and grouped-card row language. Folder and Inbox lists use date-grouped inset cards with Notes-style headers and separators, while folder-scoped rows omit their already-known folder location.
- Lesson: Merging data sources is incomplete until their presentation model is also unified; contextual metadata should disappear when navigation already communicates it.

### 177. One merged Inbox and monochrome folder hierarchy
- Problem: The library still exposed Daily and All Notes as synthetic destinations, while Inbox.md quick notes and Markdown files inside an existing Inbox folder appeared as two separate roots. Filled yellow folder symbols also made the hierarchy feel inconsistent with the quieter Inbox treatment.
- Fix: The home now contains only the merged 000-inbox and real non-Inbox top-level folders. Opening 000-inbox shows both quick notes from Inbox.md and Markdown notes stored anywhere under the top-level Inbox folder without moving either source. Daily and All Notes are removed from the home hierarchy, and folder symbols use monochrome outline variants with neutral black-and-white styling.
- Lesson: A folder-first library should consolidate equivalent sources at the presentation boundary while preserving the files on disk, and hierarchy icons should share one restrained visual language.

### 176. Unified library hierarchy and native glass editing bar
- Problem: The iPhone home split the authorized library's fixed note entries and real top-level folders into separate `mudsbuild` and `Folders` cards, open-note reading still carried a bottom action group, note rows could require tapping directly on their text, and the editor accessory was only a material strip rather than native Liquid Glass.
- Fix: The home now presents `000-inbox`, Daily, All Notes, and every real first-level folder in one library card, with attachments, Recently Deleted, and Settings in a separate utility card. Common folder names receive semantic SF Symbols. Reading mode is fully chrome-free while long press preserves its document actions, list and search rows expose their entire width as a hit target, and iOS 26 renders the keyboard editing controls over a system glass capsule with a material fallback on older systems.
- Lesson: A local-first library should mirror its real root hierarchy in one visual group; utility destinations and transient editing tools need their own clearly separated system surfaces.

### 175. Quiet note chrome and Notes-style editing tools
- Problem: Reader and editor actions crowded the top of an open note, while the editing controls used individually boxed custom buttons that did not match Apple Notes and disappeared when moved into a system bottom bar behind the keyboard.
- Fix: Open notes now keep their top edge free of buttons in both reading and editing states. Reader actions stay in the native glass bottom group, and the editor uses a compact borderless input-accessory row above the keyboard for attachments, audio, formatting, checklists, undo, redo, and save.
- Lesson: Note editing controls belong with the keyboard, while document chrome should stay quiet; system bottom bars are suitable for reading controls but cannot replace a keyboard-visible editing accessory.

### 174. Restore the accepted native Notes command row
- Problem: A later toolbar revision reintroduced a custom search field and voice action, regressing the previously accepted Apple Notes-like bottom silhouette.
- Fix: iOS 26 again uses the system Search toolbar item with a fixed native gap before the independent New Note control, matching the earlier `Adopt native Notes toolbar grouping` implementation; older iOS keeps the existing fallback.
- Lesson: When a visual baseline has already been approved, restore that exact system composition instead of approximating it with another custom glass arrangement.

### 173. Native iOS 26 note navigation and reader controls
- Problem: Folder actions drew their own card shapes inside the system toolbar, note readers opened as half-height sheets without an explicit return action, and reading mode had no bottom command bar.
- Fix: Folder, list, and reader actions now let the iOS toolbar provide native Liquid Glass grouping and press feedback. Readers open at full height with Back, Share, and More controls, plus a working bottom group for checklist, attachments, formatting, and composing a new note.
- Lesson: On iOS 26, toolbar placement should describe control relationships while the system owns their glass shape and interaction response; drawing circles and capsules inside toolbar labels produces nested chrome and weaker navigation cues.

### 172. Stable iPhone input-method composition
- Problem: The rich Markdown editor reapplied attributes and published SwiftUI state for every provisional marked-text change, interrupting Chinese and other composition keyboards while typing.
- Fix: The UIKit editor now leaves marked text under input-method ownership, defers SwiftUI synchronization and Markdown styling until the composition commits, and verifies that autosave keeps the keyboard active for continued editing.
- Lesson: A rich-text bridge must treat marked text as provisional UIKit state; rewriting text storage during composition can terminate the input session even when the visible string looks valid.
### 171. Search-first iPhone widget actions
- Problem: The existing iPhone widget compressed text, audio, and image capture into a small surface even though a small WidgetKit family cannot reliably expose multiple independent tap targets, and it offered no direct path into note search.
- Fix: The small widget is now a focused Quick Note launcher with clearer hierarchy. A separate medium Mudsnote Actions widget adds a full-width Search Notes row above equal Voice input and Quick Note actions. Search uses a new `mudsnote://search` route that survives cold launch and authorized-folder loading, then focuses the native library search field exactly once; capture actions retain the existing durable text/audio routes.
- Lesson: Widget families should match their real interaction capacity: one decisive action in a small widget, multiple explicit links in a medium widget, and deep links that carry intent through app bootstrap instead of stopping at a generic home screen.

### 170. Unified native iPhone note entry and gesture-driven editing
- Problem: New Note and Quick Note exposed competing entry points, the capture commands consumed two visual rows, the library search bar was custom-built, and a checklist gesture prevented normal taps from moving the editor caret. Open notes also duplicated the sheet drag gesture with explicit share and full-screen controls.
- Fix: New Note now opens the durable capture composer and dismisses after submission; the lightning entry is gone. Eight compact capture actions fit one borderless row, library search uses the native bottom toolbar, and the black New Note symbol remains visually primary. Open notes use the native sheet grabber to move between half and full height, omit note-level share/full-screen buttons, default the caret to the end, and reserve the checklist recognizer exclusively for checklist markers so ordinary taps move the caret normally.
- Lesson: A Notes-style iPhone flow is clearest when system containers own search and sheet movement, while custom gestures are narrowly gated so they never compete with native text selection.

### 169. Notes-style folder nesting by drag on iPhone
- Problem: Folder management could create, rename, move, and delete folders, but nesting still required opening a menu; Apple Notes lets users directly drag one folder onto another.
- Fix: Edit mode now exposes a dedicated drag handle beside each real folder. Dragging a handle onto another folder shows a yellow drop highlight, rejects self/descendant cycles, and routes the accepted move through the existing atomic folder lifecycle before refreshing counts and showing confirmation. Normal browsing retains its original navigation, swipe-delete, and long-press menu behavior.
- Lesson: Native drag-and-drop should be scoped to a mode with explicit affordances when the same row already owns navigation and a context menu; this preserves familiar gestures while making hierarchy editing discoverable.

### 168. Notes-style swipe-to-move on iPhone
- Problem: Note rows exposed Delete after a left swipe, but Move remained hidden in the long-press menu, making a common Apple Notes organization flow slower and harder to discover.
- Fix: Added Move beside Delete in the trailing swipe actions and a native half-sheet destination picker that moves the note atomically to the top level or another folder, refreshes the list in place, and preserves the existing pin, rename, batch, and opened-note lifecycle actions.
- Lesson: High-frequency lifecycle actions should be reachable from the list gesture users already know; reusing the existing atomic move operation keeps the new surface consistent without duplicating data logic.

### 167. Notes-style attachment presentation on iPhone
- Problem: Opened iPhone notes always rendered attachments at their largest presentation, consuming most of a half-sheet and offering no Apple Notes-style per-attachment or per-note density control.
- Fix: Added persistent Small, Large, and Plain Link choices to every attachment context menu plus Set All to Small/Large in Note Options. Preferences follow note, folder, and attachment renames/moves, clear on permanent deletion, preserve existing attachment actions, and never rewrite portable Markdown.
- Lesson: Attachment density is view state rather than document content; keeping it in a lifecycle-aware preference store preserves Markdown portability while making half-sheet reading and editing materially faster.

### 166. Main-window Markdown routing and quieter quick capture
- Problem: Finder-opened Markdown files still appeared in the compact quick-entry editor, and quick capture ended with two wide dialog-style text buttons whose accent treatment overwhelmed the lightweight panel.
- Fix: External `.md` and `.markdown` files now open as selected rows in the three-pane library, remain visible across background snapshot refreshes, preserve pending edits in the previously selected note, and save back to their original paths. Quick capture keeps its destination shelf but replaces the wide Cancel/Save pills with compact native `xmark` and `checkmark` actions using transparent idle states and hover feedback.
- Lesson: File opening belongs to the app's primary workspace; fast capture should reserve visual weight for content and reveal completion controls through familiar symbols and interaction state.

### 165. Native Markdown document opening
- Problem: The packaged app did not declare Markdown document support or handle Launch Services open-file events, so Finder could not deliver `.md` files to Mudsnote.
- Fix: Registered `.md` and `.markdown` as editable document types, added cold- and warm-launch AppKit file-event handling, and added native File > Open and Command-S actions. External documents now save in place without title-based renaming or a save-location prompt.
- Lesson: Library-note updates and external-document saves need separate path semantics; title-based filenames are appropriate inside the managed library but unsafe for files opened from Finder.

### 164. Native list and gallery modes
- Problem: The macOS library could only browse notes in the three-pane list, while Apple Notes also provides a wide visual gallery for scanning note previews.
- Fix: Added a persistent native `NSCollectionView` gallery behind View > Show as Gallery (`Command-2`) and Show as List (`Command-1`). Gallery mode collapses the note-list split item, reuses the loaded 240-note projection and thumbnail cache, preserves multi-selection and context actions, opens cards back into the same editor, and returns to list mode for New Note. Hidden gallery state keeps only its lightweight projection and never instantiates preview cells or triggers thumbnail work. The installed app was checked against Apple's official gallery reference and the first compressed-card layout found by real-app QA was corrected.
- Lesson: A native collection view still needs explicit internal width constraints; item-size configuration alone does not prevent stack views from compressing preview content to its intrinsic minimum.

### 163. Guard expanded source-action icon scale
- Problem: A runtime screenshot showed Add Folder and Sidebar Toggle at the generic toolbar-symbol scale even though the source-action constant was already calibrated separately.
- Fix: Added a regression against the images installed on the actual expanded toolbar controls: Add Folder must retain a `20x15pt` configured canvas and Sidebar Toggle an `18x14pt` canvas. Repackaged the current source into `/Applications/Mudsnote.app` so the installed artifact uses the dedicated `13pt` native SF Symbol configuration instead of a stale generic build.
- Lesson: A layout constant does not prove the image that AppKit ultimately installs on a toolbar button; test the configured runtime control and keep the packaged app synchronized with the verified source.

### 162. Correct full-library custom sorting
- Problem: Title and creation-date sorting only reordered the 240 most recently edited notes, so a globally first title, newest creation date, or older pinned note could remain outside the visible result window.
- Fix: Added a bounded-memory, chunked top-K projection over the complete selected scope. Sorting and grouping changes now reproject from the loaded snapshot, preserve date-group and pinned ordering, and retain the fast early-stop path for default edit-date navigation. Native source cells now expose `AXPress`, and the installed-app smoke uses that current semantic while waiting within a fixed window for autosave instead of racing its `800ms` debounce.
- Lesson: A visible-result limit must be applied after the active global ordering, not before it; bounded top-K selection provides correct semantics without materializing or fully sorting all 10,000 records.

### 161. Bounded source-scope projection
- Problem: Inbox, folder, and tag navigation filtered the complete 10,000-note snapshot into a temporary array before keeping only the first 240 visible notes, creating avoidable main-thread scanning and allocation.
- Fix: Added a shared bounded projection that preserves snapshot order, stops as soon as the visible limit is reached, and allocates only the result capacity. A regression proves 240 alternating matches visit 479 of 10,000 inputs instead of all 10,000.
- Lesson: Snapshot-first navigation also needs bounded in-memory work; removing filesystem I/O is not enough if a UI action still materializes every matching record.

### 160. Reference-aligned source row highlights
- Problem: Source-row selection and hover reused the scroll content insets, shifting their rounded surface `4pt` right and shrinking a `32pt` row to a `30pt` highlight even though the icon and label content was already aligned.
- Fix: Added independent `10/10/0pt` highlight insets for `LibrarySourceOutlineRowView`, moving selection and hover left without changing outline indentation, content insets, row content, or scroll geometry.
- Lesson: Scroll content padding and row highlight geometry are separate contracts; sharing constants can compound native outline insets and hide a systematic offset.

### 159. Reference-sized toolbar and source icons
- Problem: After the expanded source actions were corrected, New Note remained slightly undersized, grouped editor symbols were slightly oversized, `Aa` was visibly too small, and source-row symbols were still downscaled by an undersized image slot.
- Fix: Gave New Note its own `13pt` symbol configuration, changed grouped symbols to `13pt`, restored native `Aa` to `17pt`, and enlarged source-row image slots to preserve the existing `15pt` system-symbol canvas while keeping label origins aligned.
- Lesson: AppKit symbol point size, image canvas, image-view bounds, and visible glyph boundary are separate measurements; tune each control family independently from equal-scale rendered evidence.

### 158. Reference-sized source toolbar symbols
- Problem: Expanded Add Folder and Sidebar Toggle used the correct native SF Symbols, but shared the generic `19pt` toolbar configuration and rendered visibly larger than Apple Notes.
- Fix: Added a dedicated `13pt` source-action symbol configuration and applied it consistently during toolbar creation, state refresh, and sidebar visibility transitions without changing button frames or collapsed glass controls.
- Lesson: Native controls still need per-symbol optical sizing; validate the rendered glyph boundary rather than the nominal `NSImage.size` canvas.

### 157. Native account and tag disclosure
- Problem: After the source list moved to `NSOutlineView`, `iCloud` and `Tags` were still flat heading rows, so they lacked Apple Notes' native expandable-parent semantics, system disclosure actions, and hierarchical indentation.
- Fix: Made both headings real outline parents, nested All iCloud, folders, Recently Deleted, and tags beneath them, persisted expand/collapse through AppKit notifications, and kept collapsed groups in the model so row virtualization and snapshots remain stable. Collapsed groups now defer unnecessary folder/tag loading, and source selection is restored when a group reopens.
- Lesson: Native controls only deliver their full behavioral and accessibility value when the data model uses their real hierarchy; visually grouping flat rows preserves avoidable custom state machinery.

### 156. Native source outline navigation
- Problem: The source sidebar visually approximated Apple Notes but still rebuilt a custom stack of buttons, so disclosure, keyboard traversal, scrolling, row reuse, inline editing, and accessibility behavior had to be maintained independently from AppKit.
- Fix: Replaced the custom source-button stack with a native `NSOutlineView` source list, preserving Mudsnote's folder/tag/trash scopes while moving hierarchy disclosure, keyboard navigation, field-editor-backed rename/create, row reuse, context menus, and drag/drop onto public AppKit primitives. Folder lifecycle projections remain snapshot-first and deferred scans stay off the main actor.
- Lesson: Apple Notes' private implementation is unavailable, but matching its public AppKit architecture removes custom interaction code and improves large-library behavior more reliably than pixel-only styling.

### 155. State-matched collapsed Notes geometry
- Problem: Collapsed visual QA still compared against an expanded Notes screenshot, hiding that the note list was about `20pt` too wide, the sidebar toggle was oversized, the library title sat too far right, and the titlebar bottom edge was missing.
- Fix: Added the supplied collapsed Notes reference and same-region capture path, tightened the default/minimum note column from `220pt` to `200pt` with a versioned migration, added native pane separators, switched the collapsed toggle to a fixed `30pt` macOS 26 glass circle, and reclaimed `24pt` of reserved toolbar space for the collapsed title while preserving expanded geometry.
- Lesson: Responsive shell states need their own point-scale references; an expanded full-window comparison cannot validate collapsed toolbar ownership or pane boundaries.

### 154. Snapshot-first library navigation
- Problem: When the library snapshot was still empty, source navigation and several post-mutation refreshes could synchronously enumerate up to 10,000 Markdown files on the main thread, making ordinary browsing vulnerable to large-library stalls.
- Fix: Made UI reloads consume only an explicit or in-memory snapshot and schedule cancellable background validation for disk reconciliation. Save, move, trash, restore, folder rename, and folder deletion now update snapshot paths, metadata, and thumbnail references immediately so lifecycle actions remain consistent without rescanning.
- Lesson: A cache-first navigation path is only truly nonblocking when every mutation maintains that cache atomically; a hidden empty-cache fallback can reintroduce the entire filesystem cost.

### 153. Scan-free drag targeting
- Problem: The first drag-to-folder hit test synchronously indexed up to 10,000 Markdown files on the main thread to build a movable-path cache, so a pointer interaction could stall on a large library.
- Fix: Replaced the scan and its invalidation machinery with constant-size configured-root containment checks while retaining extension, existence, same-folder, trash, external-file, and attachment-directory guards.
- Lesson: Drag validation belongs on cheap path metadata already in memory; interaction hit testing must never trigger a library-wide index pass.

### 152. Notes-like group breathing room
- Problem: Group titles aligned with Apple Notes, but their first note began about `6pt` too close to the heading, making `Today` and recency sections look compressed.
- Fix: Increased group rows from `48pt` to `54pt` while increasing the title bottom inset from `6pt` to `12pt`, preserving the title baseline and assigning all added space below it.
- Lesson: Section rhythm should move content independently from labels; paired height/inset changes make that intent measurable and regression-testable.

### 151. Reference-aligned editor origin
- Problem: After correcting reference backing scale and pane proportions, the editor date still began about `6pt` above Apple Notes and the title remained another `3–4pt` too close to it.
- Fix: Moved the safe-area editor origin from `12pt` to `18pt` and refined date-to-title spacing from `30pt` to `34pt` using the state-matched content comparison.
- Lesson: Editor rhythm should be calibrated as two independent measurements: the pane's safe-area origin and the spacing between semantic rows.

### 150. Compact Notes pane proportions
- Problem: Corrected point-scale comparisons showed the default source and note-list panes were still `250/250pt`, visibly wider than Apple Notes' roughly `212/200pt` columns and especially oversized after source collapse.
- Fix: Tightened both defaults to a conservative `220/220pt`, resized their internal row/table geometry, and added a versioned migration that replaces only untouched `250pt` defaults while preserving manually resized panes.
- Lesson: Reference-scale shell fidelity depends on pane proportions, but layout migrations must distinguish obsolete defaults from deliberate user geometry.

### 149. State-accurate toolbar geometry
- Problem: The empty-state Apple Notes reference lost its Retina DPI metadata, so visual QA rendered it at half scale; the New Note button also remained on the list side of the tracked editor divider, widening and crowding both expanded and collapsed headers.
- Fix: Added explicit `2x` metrics for the checked-in Retina references, deterministic expanded/collapsed fixture state, and moved New Note across the tracked divider into the editor-side toolbar region.
- Lesson: Window chrome must be compared in points from trustworthy backing-scale metadata, and toolbar ownership is defined by split-view separators rather than item proximity alone.

### 148. State-matched editor visual QA
- Problem: The content fixture silently compared against the empty Apple Notes reference, making the editor title rhythm appear tighter than the actual content state.
- Fix: Routed empty and content fixtures to their matching checked-in references and restored the content date-to-title spacing to `30pt` based on the true content comparison.
- Lesson: Visual geometry changes require state-matched references; an empty-state screenshot cannot validate content rhythm.

### 147. Unoccluded first note row
- Problem: Selecting the first note let the floating recency header cover its title and preview, making an empty note appear as a gold row containing only its folder; disabling the float then exposed that the list itself entered the full-size titlebar.
- Fix: Disabled floating table group rows and anchored the note-list stack to its pane safe area, preserving the toolbar title/count while keeping `Today` and the complete first note row below it.
- Lesson: Full-size titlebars require explicit safe-area boundaries in every pane, and floating table groups are unsafe when selection-driven scrolling can place content beneath them.

### 146. Immediate native toolbar menus
- Problem: Toolbar menus were anchored correctly but still waited for a normal button mouse-up, unlike the immediate menu-tracking rhythm in Apple Notes.
- Fix: Added a dedicated menu-trigger button that highlights on mouse-down, enters menu tracking immediately, and clears highlight only after the menu closes; applied it only to list options and `Aa`.
- Lesson: Menu fidelity is behavioral, not only positional; command buttons and menu triggers should remain distinct control types even when their icons share the same toolbar surface.

### 145. Quiet saves and native sidebar collapse
- Problem: Autosave replaced the editor date with transient save copy, sidebar collapse snapped without matching the Notes collapsed toolbar, the right-side share/more group was unnecessary, and toolbar menus used inconsistent fallback anchors.
- Fix: Kept the displayed date stable while editing and refreshed it from the saved file timestamp, added a native 0.22s sidebar collapse with state-specific toolbar controls, removed the share/more group, unified toolbar menu anchoring, darkened the rounded sidebar material, and routed visual QA to a physical external display when available.
- Lesson: A Notes-like shell depends as much on state transitions and quiet feedback as static geometry; toolbar composition should change with pane visibility instead of merely hiding pane content.

### 144. Safe-area editor rhythm
- Problem: After enabling full-size content for the native sidebar, the editor date row entered the titlebar and the 30pt title remained visibly larger than Apple Notes.
- Fix: Anchored the editor stack to the window safe area, reduced the title to 24pt, and reset date-to-title spacing to 8pt while preserving the 15pt body.
- Lesson: Full-height sidebars require each neighboring pane to define its own titlebar-safe content boundary; compensating with oversized spacing is fragile.

### 01. Initial MVP
- Problem: No working app yet.
- Fix: Built a menu bar Markdown capture app with global hotkey, recent notes, settings, and app packaging.
- Lesson: Start with a real `.app` target early so menu bar, focus, and hotkey behavior are tested in the correct runtime shape.

### 02. Modernized visual shell
- Problem: First UI pass was too plain and lacked per-note save path selection.
- Fix: Added glass-style shell, updated settings UI, and per-note folder selection.
- Lesson: Keep file persistence simple first, but expose storage choice early because it affects real adoption.

### 03. Things-style quick entry
- Problem: Capture window felt oversized and low-utility.
- Fix: Reworked the capture UI toward a compact quick-entry layout and added search, autosave drafts, and borderless behavior.
- Lesson: Fast-capture tools live or die on window size, focus behavior, and default actions more than on feature count.

### 04. Rounded translucent visual pass
- Problem: The capture bar and glass treatment still felt heavy.
- Fix: Rounded the main input shell and increased overall translucency.
- Lesson: In floating tools, fewer surfaces and lighter contrast usually outperform dramatic panel stacking.

### 05. Compact shell tuning
- Problem: Outer frame, title area, and body were still too large and opaque.
- Fix: Tightened the card, reduced corner emphasis, and added better transparency balance.
- Lesson: Size and spacing problems are often more important than decorative styling.

### 06. Golden-ratio resize pass
- Problem: Window proportions still looked stretched.
- Fix: Resized the panel closer to a 1.62:1 ratio.
- Lesson: Quick-entry windows benefit from card-like proportions instead of long horizontal slabs.

### 07. Further size reduction
- Problem: Capture still felt too large for “flash note” use.
- Fix: Reduced overall size again and tightened content spacing.
- Lesson: For capture tools, bias toward smaller defaults and expand only when content proves the need.

### 08. Bottom bar compression
- Problem: Bottom controls consumed too much visual weight.
- Fix: Reduced bottom area height and compressed controls.
- Lesson: Bottom bars should support the editor, not compete with it.

### 09. System-radius refinement
- Problem: Corner radii and folder interaction still felt off-pattern.
- Fix: Reduced corner radius to feel more native and moved folder choice toward inline interaction.
- Lesson: Matching macOS window geometry matters more than strong custom styling.

### 10. Settings-driven directories
- Problem: Directory management was incomplete and visually fragmented.
- Fix: Added managed directories in settings and simplified the bottom structure.
- Lesson: Configuration should be centralized; don’t force operational UI to carry setup responsibilities.

### 11. Live opacity control
- Problem: Transparency was static and hard to tune.
- Fix: Added opacity control in settings and propagated it to active windows.
- Lesson: Visual tuning options need live preview or users will keep guessing and reopening.

### 12. Real-time opacity application
- Problem: Opacity only affected part of the surface and button position changes looked ineffective.
- Fix: Applied opacity to the whole shell and corrected layout assumptions.
- Lesson: If a spacing change “does nothing,” the issue is usually the parent constraint model, not the spacing constant itself.

### 13. Blur + stronger opacity floor
- Problem: Low-opacity settings still felt too transparent.
- Fix: Raised the opacity floor and added stronger blur treatment.
- Lesson: Transparent windows need blur and darkness together; transparency alone just looks washed out.

### 14. Unified single editor surface
- Problem: Separate title and body regions broke visual unity.
- Fix: Merged title/body into one Markdown editor surface and replaced the old footer arrangement.
- Lesson: A single editing surface reduces cognitive overhead and makes toolbar behavior easier to reason about.

### 15. WYSIWYG rich text round-trip
- Problem: Raw Markdown markers in the editor hurt usability.
- Fix: Added rich rendering for headings, lists, checkboxes, emphasis, and Markdown round-trip serialization.
- Lesson: Once rich rendering exists, every edit path must preserve round-trip safety.

### 16. Shortcut routing cleanup
- Problem: Editor shortcuts were unreliable and some toolbar options were visually noisy.
- Fix: Simplified the toolbar and moved formatting shortcut handling higher in the event chain.
- Lesson: Borderless floating editors often need explicit shortcut routing instead of relying on default responder behavior.

### 17. Focus-state and hover cleanup
- Problem: Focus visuals and toolbar state were inconsistent.
- Fix: Normalized focus/hover styling and removed special-case save emphasis.
- Lesson: In compact toolbars, consistency beats “primary action” coloring almost every time.

### 18. Standard edit commands + active format state
- Problem: Copy/paste and selection-based toolbar state were incomplete.
- Fix: Forwarded standard edit commands explicitly and lit toolbar buttons based on cursor/selection state.
- Lesson: Standard editing commands should be treated separately from app-specific formatting commands.

### 19. Font, paste, scrollbar, and save polish
- Problem: Pasted content brought in foreign fonts and the shell controls still felt rough.
- Fix: Normalized pasted text, unified font sizing, tightened the scrollbar, and refined save button spacing.
- Lesson: Paste normalization is mandatory in rich editors, not a polish task.

### 20. Inline tags and slash commands
- Problem: Path selection consumed space and tagging/commands were missing.
- Fix: Removed file-path UI from the capture bar, added inline tags, YAML tag persistence, and initial slash commands.
- Lesson: Secondary metadata entry should happen inline whenever possible.

### 21. Smaller list glyphs and better tag flow
- Problem: Bullet/checklist visuals were clumsy and tag creation interrupted typing.
- Fix: Refined list glyphs, enabled checklist toggling, and stopped showing tag popovers when no match existed.
- Lesson: Suggestion UI should never block free typing when there is no useful suggestion.

### 22. Bracket shortcuts and immediate list rendering
- Problem: Checklist shortcuts and empty list lines did not render immediately.
- Fix: Added `[]`/`【】` checklist shortcuts and immediate visual rendering for empty bullet/ordered lines.
- Lesson: Structural shortcuts must provide instant visible feedback or users think they failed.

### 23. Resizable panel and inline tag rendering
- Problem: Window size was fixed and tags still depended on footer UI.
- Fix: Enabled panel resizing, removed bottom tag chips, and rendered tags inline in blue at their original positions.
- Lesson: If metadata already exists in document content, don’t mirror it in a second control surface unless needed.

### 24. Drag bar and tag submission fixes
- Problem: Resizing artifacts persisted and tag submission was inconsistent on Enter/Space.
- Fix: Added a top drag bar, disabled some live-resize effects, and made Enter/Space commit tags with neutral post-tag typing attributes.
- Lesson: Temporary formatting state after structured insertion is a common source of “why is my next text blue/bold” bugs.

### 25. Lightweight inline suggestion surface
- Problem: Tag suggestions were too heavy and backspace could still feel stuck.
- Fix: Replaced popover-style suggestions with an in-window floating list and preserved cursor offsets during line re-render.
- Lesson: Re-rendering a rich text line must preserve selection offsets, or backspace/editing will feel broken immediately.

### 26. Right-aligned save, resize-path switch, and scroll visibility
- Problem: Footer alignment, live-resize artifacts, and list newline scrolling still needed work.
- Fix: Switched to content-layer shadow rendering with explicit `shadowPath`, restored toolbar-left/save-right footer layout, and forced selection scroll-on-insert.
- Lesson: Transparent borderless resizable windows are sensitive to how shadows are rendered; when artifacts remain, document the limitation and separate it from ordinary layout issues.

### 27. Quick-capture toggle + window position memory
- Problem: Pressing the capture hotkey always tried to show or recreate the quick-capture panel, so an in-progress draft could not be toggled hidden/visible and the panel forgot its previous position.
- Fix: Retained hidden quick-capture controllers when they still had meaningful draft content, toggled them with the hotkey instead of recreating them, and persisted the panel origin for future new quick-capture windows.
- Lesson: For floating capture tools, visibility state and content state are separate concerns; cleanup logic must not treat a hidden draft window like a closed disposable window.

### 28. Quick-capture frame memory + unconditional toggle reuse
- Problem: The first toggle implementation still depended too much on content-state checks, which made show/hide unreliable in practice, and only the origin was remembered instead of the full window shape.
- Fix: Reused the same quick-capture controller until the window is actually closed, toggled visibility directly on that controller, and persisted the full frame (`x/y/width/height`) so both position and size come back.
- Lesson: Floating capture windows are easier to reason about when their lifecycle is tied to "closed vs not closed" instead of "currently visible and non-empty".

### 29. Configurable save shortcut + floating note mode
- Problem: Quick capture only had one global shortcut and one save affordance, so there was no way to add a second always-on-top note surface or trigger save from a configurable `Command+Return`-style shortcut.
- Fix: Split settings into quick-capture hotkey, floating-note hotkey, and save shortcut; added a second floating-note controller with its own draft/frame memory and reused the existing editor layout without the save button.
- Lesson: As soon as one compact tool gains multiple entry points, treat global shortcuts, in-editor shortcuts, and window modes as separate configuration layers instead of overloading a single hotkey field.

### 30. Structural refactor — god objects split into focused files

- Problem: Three source files had grown into large god objects that were hard to navigate and modify safely: `MudsnoteCore.swift` (841 lines, all persistence mixed together), `AppUI.swift` (981 lines, unrelated chrome helpers sharing a file), and `EditorWindowController.swift` (2106 lines, every editor concern in one class). Making a targeted change in any one required reading hundreds of lines of unrelated code.
- Fix: Split each god object into focused files without changing any behavior or public API. `MudsnoteCore.swift` became six files (`Models`, `NoteStore`, `NoteStore+Settings`, `NoteStore+Migration`, `NoteStore+Drafts`, `NoteStore+Notes`, `NoteStore+Search`). `AppUI.swift` became eight files under `Chrome/` (`Helpers`, `Palette`, `OpacityMath`, `Surfaces`, `Buttons`, `Scrolling`, `Panels`, `DragHosts`). `EditorWindowController.swift` became seven files via Swift extensions (`+UI`, `+TextHelpers`, `+Draft`, `+Formatting`, `+TagsAndSuggestions`, `+Save`, `+Appearance`). All 21 tests pass and the packaged app quick-capture/save flow was confirmed.
- Lesson: Splitting a large Swift class into per-responsibility extension files (one extension per file) is a zero-risk refactor if you change `private` to `internal` on cross-file members — the module boundary still prevents external access, and the tests verify nothing changed.

### 31. List prefix deletion resets paragraph state

- Problem: Deleting the visible checkbox/list marker could leave the line internally marked as checklist/list, so toolbar state and Markdown serialization still treated it as a task item.
- Fix: Validate that list prefixes are still visibly intact before trusting stored paragraph attributes, and normalize a damaged list-prefix line back to a plain paragraph during editing.
- Lesson: Rich-text structural state must be invalidated when the visible structural marker is deleted; otherwise display, toolbar state, and saved Markdown drift apart.

### 32. Standard Settings and behavior preferences

- Problem: Settings still used an older tab chrome with a placeholder planning section, and review found behavior bugs around repeated Settings opens, opacity preview affecting Settings, and ambiguous duplicate shortcuts.
- Fix: Moved Settings to a macOS preference-toolbar layout, added real controls for Finder reveal after save, floating-note window level, and editor spell checking, reused an already-open Settings window, kept Settings fully opaque during opacity preview, and rejected duplicate shortcut assignments before saving.
- Lesson: A Settings page should only expose controls backed by real behavior; window-level preferences also need immediate propagation to already-open panels.

### 33. Shortcut recording and Chinese UI

- Problem: Shortcut settings still required typing strings like `option+r`, which is fragile and unlike macOS shortcut preferences; the visible app UI also still mixed English labels with Chinese usage.
- Fix: Added recorder-style shortcut controls that capture real key events and display macOS shortcut symbols, normalized captured shortcuts back into the existing persisted format, and switched the main menu, Settings, search, editor chrome, slash commands, alerts, and status labels to Chinese.
- Lesson: Shortcut configuration should capture keyboard events before window key equivalents can consume them; UI language should be changed across the user-visible flow in one pass instead of per-panel.

### 34. Local AI command layer

- Problem: The project needed AI capability without turning a fast Markdown capture app into a bulky chat workspace.
- Fix: Added an opt-in local Ollama AI provider, Settings controls, editor context-menu actions, and `/summarize`, `/fix`, `/todos` slash commands with preview-before-apply behavior.
- Lesson: AI fits Mudsnote best as explicit, small-scope Markdown transformations with visible privacy boundaries and no background note indexing.

### 35. Lightweight Notes-style library window

- Problem: Mudsnote could capture and search notes, but it did not yet have a lightweight desktop surface for browsing and continuing existing Markdown notes in one place.
- Fix: Added a `笔记库` menu item and `--library` launch mode that open a standard split-view notes window with a source-list sidebar, search, title field, rich Markdown editor, save action, and separate-window handoff. Added a `NoteStore.listNotes` API for all known Markdown files without changing the existing recent-first search behavior.
- Lesson: The Notes-like desktop path should stay separate from quick capture; the main window handles review and continuation while quick capture remains the fastest entry point.

### 36. Continuous iOS quick capture

- Problem: The iOS quick-capture sheet saved a memo and immediately dismissed, which made repeated mobile capture slower than the target workflow.
- Fix: Changed iOS draft sending to keep the capture sheet open by default, clear the saved draft, preserve the selected target, reset the route to text, and disable duplicate sends while a write is in flight. Reworked the target menu into a compact visible target pill so the current destination is visible without opening the menu.
- Lesson: The mobile app should optimize for consecutive capture bursts; target choice should be visible and persistent, while editing depth stays on the desktop side.

### 37. Modern icon and three-column library

- Problem: The iOS companion still used an older icon style, and the macOS library window needed another step toward the familiar Notes source list + note list + editor workflow.
- Fix: Added a reproducible modern iOS icon generator and regenerated the companion icon set. Reworked the macOS library into a three-column split view with library scopes, recent notes, Inbox, tag filters, search, note list, and the existing Markdown editor. Hardened the real-device smoke script to preflight Developer Disk Image availability and give a clear unlock prompt.
- Lesson: Keep the phone surface optimized for capture and make desktop browsing richer through lightweight structure first: source filters, stable panes, and direct editing before heavier indexing.

### 38. Default launch opens the library

- Problem: Double-clicking Mudsnote could leave the user in the menu bar or floating-note path instead of opening the new Notes-like main interface.
- Fix: Changed ordinary no-argument launches and app reopen events to show the `笔记库` window by default, while preserving explicit `--quick-capture`, `--floating-note`, `--search`, `--preferences`, and `--library` launch modes.
- Lesson: Once a desktop app gains a real main workspace, direct launch should reveal that workspace; quick capture remains an explicit fast entry point, not the default app identity.

### 39. Apple Notes-style date grouping

- Problem: The desktop library had three panes, but the middle note list was still a flat table and did not read like Apple Notes' time-sectioned note list.
- Fix: Added non-selectable date group rows for today, yesterday, previous 7 days, previous 30 days, and older years. Left-aligned the note cards and replaced the default selected row with a Notes-like golden highlight. The first real note still auto-selects, tag/search filtering still works, and group rows are skipped by selection.
- Lesson: Faithful Notes parity is mostly information architecture before decoration; sectioning the note list by recency makes the library feel immediately more native.

### 40. Notes-like source counts

- Problem: The left source list still lacked Apple Notes' quick count cues, so folders and tags did not communicate scope size at a glance.
- Fix: Added right-aligned counts to the main library scopes and tag rows while preserving the existing button-based filtering behavior. The source rows keep their click targets, selected tint, and tag filtering test coverage.
- Lesson: Sidebar parity should improve scan density without changing the storage model; count overlays are a lightweight step before deeper folder hierarchy work.

### 41. Native Notes-like library toolbar

- Problem: The main library still carried search, new-note, open, and save controls inside content panes, which made the shell feel like a custom browser rather than Apple Notes.
- Fix: Added a native `NSToolbar` with icon-first actions for adding a folder, toggling the source list, creating a note, opening a note separately, saving, and searching. Moved search into the right side of the toolbar, added real folder rows to the source list, and centered the editor status/date row above the note title. Changed the launch list to use recent-backed metadata first so the direct-open library appears before any full directory indexing work.
- Lesson: P0 Notes parity should move global actions into native window chrome before deeper feature work; shell structure changes make the app feel closer to Notes only if the app still opens immediately.

### 42. Launch-safe recent metadata

- Problem: The packaged app could start a process without showing a window because the status menu and library source list synchronously read recent file attributes and scanned tags before the main library appeared.
- Fix: Made recent-file listing IO-light by deriving display titles and stable dates from stored paths, save-time metadata, and filename prefixes; avoided synchronous tag scans in the library launch path; and added a regression test for stale recent paths. The library now opens directly from `/Applications/Mudsnote.app` even when deeper indexing may need to be deferred.
- Lesson: The Notes-like main window is the app identity now; expensive indexing, tag discovery, unavailable path handling, and full metadata hydration must happen after the shell is visible or in an asynchronous index layer.

### 43. Recently Deleted lifecycle

- Problem: The Notes-like library could browse and edit notes, but it still lacked the Apple Notes lifecycle path for deleting, restoring, and permanently deleting notes.
- Fix: Added a local Markdown Trash under app support with original-path metadata, a `最近删除` source-list scope, toolbar delete/restore actions, read-only deleted notes, and regression tests for delete-to-trash, restore, and permanent delete from both core storage and the library window.
- Lesson: Notes parity is not only a three-column shell; daily replacement requires reversible note lifecycle operations that keep plain Markdown files recoverable and outside a database.

### 44. Clear iOS unavailable-device diagnosis

- Problem: The iOS device smoke script reported an unavailable paired phone as a generic missing or locked device, which obscured Xcode/CoreDevice compatibility issues.
- Fix: Updated `scripts/device_smoke.sh` to detect paired-but-unavailable iPhones, print the CoreDevice list, Xcode version, and iPhoneOS SDK version, and point the user toward matching DeviceSupport/DDI before retrying.
- Lesson: Real-device verification should distinguish connection, trust, lock, and SDK/DDI compatibility failures; otherwise the next action is unclear.

### 45. Folder management and note moves

- Problem: The Notes-like library could show folder rows, but daily Apple Notes workflows still required Finder for creating folders, moving notes, renaming folders, and deleting folders.
- Fix: Added local folder creation, folder rename, note move, and folder delete-to-Trash APIs; wired the library window so new notes save into the selected folder, notes can move between folders, and folder rows expose rename/delete actions. Added core and app regression tests for the full folder lifecycle.
- Lesson: A Notes replacement needs in-app information architecture controls; showing filesystem directories is only useful once the app can manage them without leaving the three-pane workflow.

### 46. Library editor tools toolbar

- Problem: The macOS library window visually approached Apple Notes, but the main editor toolbar still lacked the everyday editing tools for formatting, checklists, tables, links, and attachments.
- Fix: Added Notes-style editor toolbar items for formatting, checklist, table, link, and attachment actions. The library editor now shares the rich Markdown command path for inline formatting and checklists, inserts readable Markdown tables and links, copies attachments into a local `Attachments/yyyy/mm/` folder, and saves standard relative Markdown links. Added app regression coverage for the toolbar items and saved Markdown output.
- Lesson: Toolbar parity should stay functional and local-first; a lightweight Notes clone can add table and attachment workflows through portable Markdown before investing in heavier rich rendering.

### 47. Notes-style more actions

- Problem: The library toolbar had gained functional editing controls, but file/lifecycle actions still crowded the top bar and made it less like Apple Notes.
- Fix: Moved open, move, save, delete, restore, reveal, and copy-path workflows into a single Notes-style more-actions menu. Added reveal-in-Finder and copy-Markdown-path actions for the selected note, kept context-menu access, and updated regression coverage for the default toolbar shape and file menu workflows.
- Lesson: Apple Notes parity is partly action hierarchy; common editing tools belong on the toolbar, while less frequent file operations should live behind a compact menu without losing functionality.

### 48. Search scope and match highlighting

- Problem: The toolbar search field could filter the note list, but it still felt unlike Apple Notes because it lacked an explicit current/all scope and did not show where the match occurred.
- Fix: Added a compact `当前 / 所有` search scope control in the note list header, switched active searches to `NoteStore.searchNotes` so results include body snippets, and highlighted matching title/snippet text in note rows. Added app regression coverage for current-folder search, all-notes search, snippets, and highlight attributes.
- Lesson: Search parity should improve retrieval feedback before adding a heavier index; scoped search and visible matches give a Notes-like result loop while keeping the storage model simple.

### 49. Notes-like shell header density

- Problem: The library still had a visible app title, a large custom source-list heading, and a generic middle-column `笔记` label, so the first screen did not match Apple Notes' quiet titlebar and scope-aware note list header.
- Fix: Hid the window title in the titlebar while preserving the system window title, tightened the note-list column width, changed the source list to compact Notes-style group labels, added a selected-scope title plus result/count line to the note-list header, and reduced the selected note card radius. Added app regression coverage for the hidden titlebar, source group label, and list title/count states.
- Lesson: Notes parity needs density contracts as much as features; the shell should communicate current scope and count without adding heavier controls or changing the Markdown storage boundary.

### 50. Note-list preview snippets

- Problem: Normal library rows showed title and metadata but no body preview, so the middle column still lacked the Apple Notes scanning loop outside active search.
- Fix: Added bounded preview hydration for the first recent-backed rows so the list shows each note's first meaningful body line while count refreshes still use the lightweight metadata path. Locked row labels to single-line truncation to prevent long titles or snippets from overlapping the compact Notes-style row layout.
- Lesson: List parity should improve scanability without turning launch into a full indexing pass; bounded visible-row hydration gives useful previews while preserving the fast shell-first path.

### 51. Darker Notes-style note list

- Problem: The middle note list still rendered as a broad gray table surface, which made the shell feel less like Apple Notes' dark list column and weakened the selected note card.
- Fix: Switched the note table to a plain transparent style, gave the list column a darker background, and kept the custom golden selection drawing. The scroll view clip now stays transparent so the list column reads as one dark pane.
- Lesson: Visual parity often depends on removing default AppKit table styling; keep native behavior, but own the background and selection surfaces where Apple Notes has a strong visual signature.

### 52. Nested folder source rows

- Problem: The source list showed only flat preferred folders, so local subfolders could not be browsed from the Notes-like sidebar even though Apple Notes relies on visible folder hierarchy.
- Fix: Added a lightweight folder-row model that expands preferred roots into indented local subfolders, reuses the existing folder scope for selection/search/new notes, updates folder counts to include descendant notes, and includes nested folders in the move-note menu. Added app regression coverage for selecting a nested folder and moving to it.
- Lesson: Folder hierarchy can be represented directly from the filesystem before adding heavier disclosure-state or metadata layers; keep the first pass local-first and bounded.

### 53. Collapsible folder disclosures

- Problem: Nested folder rows made the source list more complete, but without disclosure controls, larger local folder trees would become too long and unlike Apple Notes.
- Fix: Added chevron disclosure buttons for folders with children, default-expanded local folder trees, in-memory collapse state, and selection fallback to the parent folder when collapsing the currently selected child. Expanded the nested-folder regression test to cover collapse and re-expand behavior.
- Lesson: Folder disclosure state can stay lightweight and session-local first; the key parity behavior is visible hierarchy control without changing Markdown storage.

### 54. Deferred source folders and tags

- Problem: The active goal no longer includes iOS real-device validation, and the macOS Notes-like window still had two launch-path risks: tag rows were intentionally absent from the first sidebar shell, while real preferred folders could block direct launch during synchronous directory scans.
- Fix: Kept the first library shell lightweight by rendering root folders immediately, loading the full folder tree off the main launch path, and loading tag source rows after the window is visible. Folder disclosure and folder-management actions still refresh the current tree synchronously when the user asks for that structure. Tag rows now display as a single `#` symbol plus the bare tag name in the sidebar while preserving `#tag` in list titles and metadata. Added regression tests for deferred tags, explicit folder-tree loading, search scopes, and nested disclosure behavior.
- Lesson: Apple Notes parity should be shell-first: the three-pane window must appear on direct open before optional indexing, tag discovery, or deeper filesystem traversal can run.

### 55. Centered editor date line

- Problem: The right editor header still displayed `date · folder`, and the label could sit visually off-center, making the editor pane less like Apple Notes' centered date line.
- Fix: Changed the library editor status line to show only the formatted note date for loaded notes, moved the label into a dedicated centered date row, and kept dirty/new-note status text for transient editing states. Added regression coverage for the editor status identifier, center alignment, date-only text, and absence of folder separators.
- Lesson: Apple Notes parity depends on small information hierarchy decisions: folder context belongs in the note list/source list, while the editor header should stay focused on the note timestamp.

### 56. Note-list attachment indicator

- Problem: Library notes could insert and save Markdown attachment links, but the Notes-like middle list had no compact signal that a note contained an attachment.
- Fix: Added a lightweight `hasAttachments` flag to `NoteSearchResult`, populated it from already loaded Markdown bodies in list/search/trash/recent paths, and rendered a small SF Symbol paperclip beside the note-list metadata. The empty-search path now loads each recent note once instead of separately reading body and tags.
- Lesson: Attachment parity should reuse existing bounded hydration and search reads; list affordances should not bring back launch-time full-file scans.

### 57. Note-list keyboard actions

- Problem: The middle note list relied on mouse double-clicks and toolbar/menu actions for opening or deleting selected notes, leaving a gap versus Apple Notes' keyboard-driven list workflow.
- Fix: Added a lightweight `LibraryNoteTableView` that handles unmodified Return/Enter to open the selected note in a separate window and Delete/Forward Delete to delete or permanently delete the selected note, while leaving all other keys to AppKit's table navigation. Added regression coverage for open, delete-to-trash, and permanent-delete keyboard paths.
- Lesson: Keyboard parity should extend the existing lifecycle actions instead of creating parallel behavior; arrow-key selection remains native while high-intent keys map to Notes-like workflows.

### 58. Note-list empty states

- Problem: Empty note-list results still collapsed to a blank middle column, so failed searches and empty trash states lacked the clear edge-state feedback Apple Notes provides.
- Fix: Added a lightweight centered note-list empty label that appears for no search results, empty normal scopes, and an empty Recently Deleted scope. The state is driven by the already loaded `listRows`, so it does not add filesystem scanning or indexing work. Added regression coverage for normal hidden state, no-result search, and empty trash after permanent delete.
- Lesson: Edge-state parity should be explicit but cheap; list feedback can be UI-only when the current row model already knows whether the scope is empty.

### 59. Note-list width fill

- Problem: In the packaged macOS app, the middle note list could render as a narrow table pinned to the right side of its column, leaving large blank space and placing the scrollbar over note text.
- Fix: Added a small `LibraryNoteScrollView` that keeps the table document view left-aligned and width-filled, made the sidebar stack explicitly fill the note-list header and list container, and disabled conflicting automatic table-column resizing. Added regression coverage for the document view origin and single-column width contract.
- Lesson: AppKit scroll/table views need an explicit width contract inside stack views; visual parity depends on verifying the packaged window, not only source-level constraints.

### 60. Notes-like toolbar disabled states

- Problem: The library toolbar and menus still exposed actions in unavailable contexts, especially empty libraries and Recently Deleted, making the shell feel less like Apple Notes' context-aware command surface.
- Fix: Added shared toolbar/menu state helpers for selected-note, editable-document, move, restore, and more-actions availability. Formatting, checklist, table, link, attachment, save, move, open, delete, restore, and more actions now enable only when their current context can actually run. Context menus and action handlers share the same state. Added regression coverage for empty library, new blank note, normal selected note, and trash selection states.
- Lesson: Toolbar parity is not only icon placement; disabled state must follow the same document lifecycle rules as the editor and note list.

### 61. Markdown export action

- Problem: The Notes-like toolbar still lacked a share/export affordance, so portable Markdown actions were hidden behind reveal/copy-path workflows instead of appearing where Apple Notes shows sharing.
- Fix: Added a `square.and.arrow.up` toolbar item and matching menu action for exporting the selected note as Markdown. Export saves pending edits first, then copies the current `.md` file to a user-chosen destination without introducing a new storage format. Added regression coverage for toolbar presence, enabled/disabled export states, and exported Markdown content.
- Lesson: Share parity can stay lightweight by exporting the local source file directly; the UI gains a Notes-like affordance without adding account, sync, or proprietary document behavior.

### 62. Note-list image thumbnails

- Problem: Notes with image attachments still looked like ordinary attachment rows in the middle list, while Apple Notes uses compact thumbnails to make visual notes scannable.
- Fix: Added a lightweight optional thumbnail URL to `NoteSearchResult`, resolved from the first local Markdown image or image attachment reference. The note list now shows a clipped 46px thumbnail for existing local images and falls back to the paperclip for non-image attachments. Added core parsing coverage and app-level row rendering coverage.
- Lesson: Thumbnail parity can reuse already loaded Markdown bodies; do not add a separate media index until the visible list actually needs it.

### 63. Tighter note-list row density

- Problem: The note list was functionally rich but still a little too loose compared with Apple Notes, especially after adding thumbnails. Direct app launch also exposed a startup risk where synchronous preview hydration could hold the window at a zero-size shell.
- Fix: Reduced normal row height, tightened row vertical padding, slightly reduced the note title font, adjusted selected-card inset/radius, and sized image thumbnails to a compact 44px square. The app launch path now uses a regular activation policy, shows the library shell first, then hydrates previews and the selected note after the window is visible. Added regression coverage for the row-height, typography, and thumbnail-size contract.
- Lesson: Notes parity needs explicit density values and shell-first startup; launch should reveal the three-pane library before optional preview work runs.

### 64. In-editor local image previews

- Problem: Image attachments were visible in the note list, but opening the note still showed only Markdown image syntax in the editor.
- Fix: Render local `![alt](path)` references as bounded inline image attachments when the current note path can resolve them, while storing the original Markdown on the attachment so save/serialize remains lossless. Library and standalone editor loads now pass the current file URL as the relative image base.
- Lesson: Attachment preview parity can stay lightweight if the editor only resolves local Markdown references at render time and keeps Markdown as the source of truth.

### 65. Search keyboard result flow

- Problem: Toolbar search showed scoped results, but keyboard flow still required pointer interaction to enter the result list, load the focused result, or clear the query.
- Fix: Added search-field command handling: Down selects the first visible note result and focuses the list, Return loads the focused result into the editor, and Escape clears the query back to the current library scope. Added regression coverage for the keyboard path.
- Lesson: Notes parity depends on fast keyboard transitions between search, list, and editor; small responder-chain commands are enough before adding heavier indexing.

### 66. Search result stepping polish

- Problem: The search keyboard path could enter the first result, but reverse navigation from the search field still fell back to default AppKit behavior instead of selecting the last visible result.
- Fix: Added Up-arrow handling for the toolbar search field so it selects and focuses the last visible note result, while Return preserves the currently selected result instead of forcing the first result. Expanded regression coverage for first/last result selection.
- Lesson: Search parity is a responder-chain detail as much as a search algorithm detail; preserve the user's current result selection before loading it.

### 67. Library editor autosave

- Problem: The Notes-like library editor still behaved like a manual-save editor after typing, leaving a visible dirty state until switching notes or closing the window.
- Fix: Added a lightweight debounced autosave for editable library notes. Edits schedule a short save timer, explicit saves cancel the timer, trash remains read-only, and close still flushes pending edits. Added regression coverage that edits to an existing library note are written back automatically.
- Lesson: Apple Notes parity requires save behavior as much as visual resemblance; debounce autosave keeps Markdown files current without adding a database or background index.

### 68. Subtler autosave status copy

- Problem: After adding library autosave, the editor still used a manual-save style dirty label, which made the centered metadata line feel less like Apple Notes.
- Fix: Replaced the persistent `已修改` dirty label with short autosave-progress copy for existing and new notes, then returned to the normal date line after save. Tightened autosave regression coverage for the status transition.
- Lesson: A Notes-like editor should communicate persistence without making manual save state the main visual focus.

### 69. Editor vertical rhythm

- Problem: The library editor still used uniform vertical spacing between date, title, and body, so the right pane felt less like Apple Notes' centered date plus tight title/body composition.
- Fix: Enlarged the library note title, reduced body text top inset, widened editor side margins, and replaced uniform stack spacing with explicit date-to-title and title-to-body spacing. Added layout contract coverage for these values.
- Lesson: Apple Notes parity depends on asymmetric editor spacing; date/title/body rhythm should be encoded as a contract, not left to default stack spacing.

### 70. Search-field result stepping

- Problem: Search could jump into the note list, but repeated Up/Down commands from the search field could not step through multiple visible results before opening one.
- Fix: Kept search-field focus while Up/Down selects the previous or next visible note result, with no-selection Down starting at the first result and no-selection Up starting at the last. Return preserves and loads the selected result. Expanded regression coverage for continuous stepping.
- Lesson: Search parity is not only retrieval quality; keyboard search should let users scan result candidates before committing to the editor.

### 71. Source-list density polish

- Problem: The Notes-like library shell still had a slightly loose source list: group labels, row height, count text, and selected-row radius did not yet match Apple Notes' compact sidebar feel.
- Fix: Tightened source-list stack spacing, reduced source row height, softened selected-row corner radius, reduced group/count typography, and added layout contract coverage for the source row and count label.
- Lesson: Apple Notes parity needs the left source list to carry hierarchy through density and typography, not only through folders and counts.

### 72. Notes visual QA harness

- Problem: Visual parity was still judged from separate screenshots, and the default direct-open library window could show a focused search field that did not match the static Apple Notes reference state.
- Fix: Added the supplied Apple Notes screenshot as a project reference, added `scripts/visual_notes_qa.sh` to launch the installed app and generate a side-by-side comparison image, and changed default library focus from the search field to the note list. Added regression coverage that default show does not focus search.
- Lesson: A repeatable visual baseline turns vague Notes-like polish into concrete deltas; default focus state is part of the visual contract.

### 73. Wider Notes-like library default

- Problem: The first side-by-side visual QA artifact showed Mudsnote's main library window was narrower than the Apple Notes reference, compressing the editor pane and changing the three-pane balance.
- Fix: Increased the default and direct-open library window width from 1040 to 1160 while preserving the existing height and split-pane widths, giving the editor more room without changing the storage or navigation model.
- Lesson: Window proportion is part of Notes parity; compare captured pixels before tuning individual row and toolbar spacing.

### 74. Autosave debounce stability

- Problem: Full app test runs could starve the library editor's RunLoop-backed autosave timer long enough for the autosave assertion to miss the save, exposing a fragile debounce implementation.
- Fix: Replaced the autosave `Timer` with a cancellable `Task` debounce and changed the autosave regression to wait for the saved state instead of assuming an exact wake-up instant.
- Lesson: Notes-like autosave must be eventual and resilient under UI load; tests should assert the state contract, not a precise timer boundary.

### 75. Lightweight search index

- Problem: Notes-like search, tags, and list metadata still re-read Markdown bodies on repeated queries, which works for small folders but does not match the expected retrieval speed of Apple Notes as libraries grow.
- Fix: Added an in-memory Markdown search index keyed by search roots and file signatures. `knownTags`, `listNotes`, and non-empty `searchNotes` now share parsed entries and rebuild only when path, modification date, or size changes. Added regression coverage that modifying a Markdown file refreshes cached search and tag results.
- Lesson: Local-first Markdown can still feel indexed; cache parsed document metadata while keeping the filesystem as the source of truth.

### 76. Note-list arrow navigation

- Problem: The Notes-like note list handled open/delete keys, but Up/Down navigation still depended on AppKit defaults and could land on recency group rows instead of behaving like a note browser.
- Fix: Added explicit Up/Down handling for the library note list. Keyboard movement now skips group rows, clamps at list boundaries, scrolls the target row into view, saves pending edits, and loads the selected note into the editor. Added regression coverage for group-row skipping and note loading.
- Lesson: Apple Notes parity depends on keyboard browsing details; grouped rows are visual structure, not keyboard destinations.

### 77. Non-image attachment previews

- Problem: The rich editor rendered local image attachments inline, but PDFs and other local files still appeared as plain Markdown links, leaving attachment parity below Apple Notes.
- Fix: Added a local-file attachment chip for existing non-image Markdown links while preserving the original Markdown through serialization. Added regression coverage for file-link rendering and toolbar-inserted attachments.
- Lesson: Attachment parity can stay local-first by turning filesystem-backed links into visible editor affordances without changing Markdown storage.

### 78. Openable attachment chips

- Problem: Non-image attachment chips were visible, but still behaved like static glyphs instead of an Apple Notes-style file affordance.
- Fix: Stored the resolved local file path on rendered attachment chips, switched the editor cursor to a hand over file attachments, and opened the file through the system workspace on double-click in both library and floating editors.
- Lesson: Lightweight attachment parity should make local files directly reachable while keeping the Markdown link as the durable source of truth.

### 79. Attachment context actions

- Problem: Attachment chips could be opened with a double-click, but right-clicking them still showed only the generic editor menu instead of file-specific actions.
- Fix: Added attachment-aware editor context menus for local file chips, with open, reveal in Finder, and copy path actions in both the library and floating editors. Added regression coverage for the library attachment menu contract and hardened visual QA when window-level capture is unavailable.
- Lesson: Desktop Notes parity needs contextual file actions at the point of interaction, not only global note-level actions.

### 80. Attachment metadata and Markdown copy

- Problem: Attachment chips were actionable, but their secondary line did not identify the file type or size, and the context menu could not copy the durable Markdown link.
- Fix: Added deterministic file-type/size metadata to local attachment chips, stored that metadata on the rendered attachment, and added a copy Markdown link menu action alongside open, reveal, and copy path. Expanded attachment regression coverage.
- Lesson: A local-first Notes clone should make attachments useful as visible file objects while keeping the Markdown reference one click away.

### 81. Note-list selected card inset

- Problem: The note-list selected row still read as a nearly full-width table highlight, while Apple Notes uses a more card-like selected note with visible side inset and rounded corners.
- Fix: Increased the custom selected-row inset and radius, and aligned note-row content padding with the selected card. Added a layout contract test for the selected-card geometry.
- Lesson: Notes parity depends on selection geometry as much as color; the note list should feel like scannable cards, not a generic table.

### 82. Search index prewarming

- Problem: The lightweight Markdown index existed, but the first tags/search operation could still pay the indexing cost on the main library path.
- Fix: Added an explicit search-index prewarm API and moved deferred library tag loading onto a utility queue that prewarms the index before publishing tag rows. Added regression coverage that prewarming builds a reusable snapshot without changing search/tag results.
- Lesson: Notes-grade search can stay lightweight if the app warms filesystem metadata off the main thread before the user asks for retrieval.

### 83. Source-list loading states

- Problem: The source list loaded folders and tags asynchronously, but the folder/tag sections could look unfinished while work was pending or when no tags were available.
- Fix: Added lightweight folder and tag status rows for loading and empty states, without changing source-row selection tags or filesystem storage. Added regression coverage for initial loading copy and cleanup after folder/tag rows load.
- Lesson: Notes-like sidebars need explicit quiet states; async loading should read as intentional, not missing content.

### 84. Notes-like layout metrics

- Problem: Default window, source column, note column, search field, and row widths were scattered as magic numbers, making side-by-side Notes tuning fragile.
- Fix: Added a shared `LibraryNotesLayout` spec and wired the library window, source rows, note table, and toolbar search to it. Added regression checks for split widths, search width, and note-table resizing.
- Lesson: Pixel-level Notes parity needs one source of truth for layout before repeated visual tuning.

### 85. Active-window visual QA

- Problem: The Apple Notes comparison harness could capture Mudsnote while it was not the active foreground window, making toolbar and window chrome colors harder to compare.
- Fix: The visual QA script now explicitly activates Mudsnote before and after the launch delay, then captures the library window.
- Lesson: Visual parity checks need stable foreground state; otherwise screenshots mix product differences with OS focus differences.

### 86. Notes-like source selection tint

- Problem: The library source list still used the system accent selection tint, which appeared blue and diverged from Apple Notes' warmer dark-sidebar selected source rows.
- Fix: Added a local source-selection palette with a dark selected fill and warm foreground tint for selected icons, titles, and counts. Kept the global editor/toolbar accent unchanged.
- Lesson: Notes parity needs local surface palettes; changing the app-wide accent would make unrelated controls less native.

### 87. Note-list hover feedback

- Problem: Note-list rows had selected and keyboard states, but pointer movement over rows did not give a quiet native-feeling preview state.
- Fix: Added a subtle inset hover background for note rows only. Group headers remain non-hoverable, preserving their section-label behavior.
- Lesson: Pointer polish should reinforce existing list semantics without turning section labels into interactive-looking rows.

### 88. Note-list Markdown file drag-out

- Problem: Note-list rows still behaved like static table rows when dragged, so notes could not participate in native macOS file workflows.
- Fix: Enabled external copy dragging for note rows and exposed each note as its backing Markdown file URL. Group headers remain non-draggable.
- Lesson: Drag support should preserve the local-first contract: a dragged note is the real `.md` file, not an app-private object.

### 89. Drag notes to folders

- Problem: Notes could be moved through menus, but the library still lacked the direct drag-to-folder interaction expected from a Notes-like desktop sidebar.
- Fix: Added source-row drop targets for folders, validating dragged notes against the current Markdown library and moving them into the target folder with a subtle drop highlight. Same-folder, trash, non-Markdown, and non-library file drops are rejected.
- Lesson: Drag-to-folder can stay lightweight when it reuses the existing filesystem-backed move path instead of introducing app-private drag models.

### 90. Stable source shell for visual QA

- Problem: The Apple Notes comparison harness could capture the library before deferred source folders and tags finished loading, making screenshots show loading rows instead of the steady Notes-like sidebar state.
- Fix: Made source loading rows quiet once the sidebar has usable root folder rows, and hid transient tag-indexing copy while tags load in the background. The visual QA script now explicitly opens the library path while normal app launches keep the shell-first deferred loading path.
- Lesson: Visual QA needs deterministic state, and users benefit from the same quieter shell when background indexing is slow.

### 91. Note-list row separators

- Problem: Unselected note rows in the middle pane lacked the faint horizontal separators used by Apple Notes, so the list read more like isolated text blocks than a dense scannable note list.
- Fix: Added low-contrast inset separators for normal note rows while keeping section headers and the selected golden card visually clean. Added regression coverage for the separator geometry and opacity contract.
- Lesson: Small list chrome matters for Notes parity; separators should clarify row boundaries without competing with selection or hover states.

### 92. Note-list horizontal rhythm

- Problem: The middle pane still mixed hard-coded title, empty-state, row-content, and list-container insets, making side-by-side Notes tuning brittle and leaving the note list feeling less deliberately aligned.
- Fix: Centralized the note-list horizontal rhythm into layout constants, named the note-list stack for inspection, and exposed note-cell content insets for regression coverage.
- Lesson: Pixel-level Notes parity needs stable spacing contracts before repeated visual passes can converge.

### 93. Stateful source-list toggle

- Problem: The Notes-like sidebar toolbar button existed, but its state was not inspectable and its label did not communicate whether the source list would be shown or hidden.
- Fix: Added a tested source-list visibility contract and updated the toolbar item label, tooltip, and accessibility description as the source list is shown or hidden.
- Lesson: Toolbar parity is not only icon placement; Notes-like controls need stateful behavior that remains correct across direct clicks and future shortcuts.

### 94. Cached drag-move validation

- Problem: Dragging a note across folder rows repeatedly validated the dragged Markdown file by scanning the note library, which could become unnecessary work in large local-first libraries.
- Fix: Cached the movable Markdown path set for drag validation and invalidated it after save, move, delete, restore, and folder mutations. Added coverage that proves a moved note is immediately recognized at its new path after the cache was warmed.
- Lesson: Notes-like drag interactions need to stay responsive during hover, not only after drop; local-first validation can be fast without weakening the real-file contract.

### 95. True all-notes scope

- Problem: The `所有笔记` scope and source counts were still driven by recent-file state, so plain Markdown files copied into the library outside Mudsnote could be omitted from the Notes-like All view.
- Fix: Switched `所有笔记`, Inbox matching, and source-list counts to use the indexed full-library note results while keeping `最近` backed by recent files. Added coverage for a Finder-created Markdown file that appears in All but not Recent.
- Lesson: Local-first interoperability means All Notes must be filesystem-backed, not only app-recent-backed.

### 96. Single library snapshot per refresh

- Problem: After `所有笔记` became filesystem-backed, one library refresh could ask the Markdown index for the full library more than once while updating the note list and source counts.
- Fix: Built one full-library note snapshot per refresh and reused it for All, Inbox, folder, tag, and source-count filtering. Direct launch now renders the library shell from a lightweight recent snapshot first, then refreshes from the shared full-library snapshot after the window is visible. Expanded tag coverage so a tagged note beyond the first visible page is still found.
- Lesson: Notes-grade scale comes from reusing lightweight local snapshots, not from adding a heavier data layer.

### 97. Larger Notes-like library proportions

- Problem: The visual QA side-by-side still made Mudsnote read as a compressed Notes clone: the main window, source column, note list, and toolbar search field were all narrower than the Apple Notes reference.
- Fix: Increased the default library window size and three-column widths, widened the source rows and toolbar search field, and clamped the presented size to the current screen's visible frame so smaller displays remain usable.
- Lesson: Notes parity depends on first-launch geometry as much as individual controls; the app should open into a real desktop editor scale, not a utility-sized library.

### 98. Stronger Notes-like list typography

- Problem: After the window proportions improved, the source list and note list still read too small and light next to Apple Notes, weakening hierarchy even when the three-column layout was correct.
- Fix: Centralized library typography metrics, increased source-list row height and font sizes, raised note-list title/snippet/meta sizes, and gave note rows slightly more vertical breathing room.
- Lesson: Visual parity needs typography contracts alongside layout contracts; otherwise the app can have the right columns but still feel scaled down.

### 99. Notes-like toolbar and editor rhythm

- Problem: The side-by-side visual QA still showed the library toolbar search and editor top spacing as compressed compared with Apple Notes.
- Fix: Centralized toolbar search and editor spacing metrics, widened/tallened the toolbar search field, increased its text size, and opened up the editor top inset plus date/title/title-body spacing.
- Lesson: Toolbar balance and editor rhythm should be controlled by shared layout metrics so visual QA can tune the Notes surface without scattering magic numbers.

### 100. Copy Markdown content from library

- Problem: The Notes-like export/share surface still only exposed file-oriented actions such as Finder reveal, path copy, and exporting a separate Markdown file.
- Fix: Added `复制 Markdown 内容` to the library more menu and note context menu. It saves pending edits when needed, reads the selected Markdown file, and places the full note Markdown on the pasteboard. Trash scope keeps it disabled.
- Lesson: Richer sharing can stay lightweight by adding local Markdown destinations before introducing heavier share/export infrastructure.

### 101. System share from library

- Problem: The Notes-like toolbar showed a share-style icon, but it still launched only a save-panel export instead of offering the system share sheet Apple Notes users expect.
- Fix: Changed the toolbar share icon into a compact share/export menu with `分享...`, `复制 Markdown 内容`, and `导出 Markdown...`. The context menu and more-actions menu now expose the same system share action, and the share path saves pending edits before handing the current Markdown file to macOS sharing services.
- Lesson: Share parity can stay local-first: hand the existing Markdown file to system services instead of adding sync, accounts, or a proprietary export format.

### 102. Native menu toolbar entries

- Problem: The share/export and more-actions toolbar icons behaved like ordinary buttons that manually popped menus, which was less native than Apple Notes' menu-style toolbar controls.
- Fix: Switched both controls to `NSMenuToolbarItem`, kept their menus rebuilt with current selection/trash state, and added regression coverage that the default toolbar uses native menu toolbar items.
- Lesson: Notes-like polish should prefer AppKit's toolbar primitives when they fit; fewer custom popup paths make state and accessibility easier to keep aligned.

### 103. Multi-note file actions

- Problem: The Notes-like note list could share, copy, export, or delete only the currently loaded note, leaving multi-selected notes below Apple Notes' file-action workflow.
- Fix: Enabled multi-selection in the note list and extended file actions to the selected Markdown set. Sharing passes all selected files to macOS sharing services, path/content copy handles multiple notes, multi-export copies selected Markdown files into a chosen folder with conflict-safe names, and delete/trash works across the selected set.
- Lesson: Multi-note parity can stay lightweight by treating selected notes as plain files; no database or sync layer is needed for useful batch actions.

### 104. Selection-count action wording

- Problem: After adding multi-note actions, menus still used single-note labels like `分享...` and `移到文件夹`, and moving selected notes still only handled the loaded note.
- Fix: Added selection-count-aware labels for share, copy, export, Finder reveal, move, delete, restore, and permanent delete actions. The move-to-folder path now moves every selected Markdown note, while single-note-only open-in-separate-window is disabled for multi-selection.
- Lesson: Multi-selection parity requires the UI contract and the action contract to match; labels should tell the user exactly when an operation will affect several notes.

### 105. Multi-note drag-to-folder moves

- Problem: Dragging notes onto a source-list folder still processed only the first dragged Markdown file, so multi-selected note drags did not match the batch move behavior users expect from Apple Notes.
- Fix: Source-list folder drop targets now read all dragged file URLs, validate the full Markdown set, reject mixed invalid drops, and move every dragged note into the target folder through the existing local-first move path.
- Lesson: Drag parity should share the same batch action contract as menus; hover validation stays fast through the existing movable-path cache while the drop keeps real `.md` files as the source of truth.

### 106. Persistent lightweight search index

- Problem: The Notes-like library could prewarm a Markdown search index only in memory, so relaunching a large local library still had to parse every Markdown file again before search, tags, and All Notes felt fully warm.
- Fix: Added an App Support JSON cache for the lightweight search snapshot. The cache is used only when the root set and every Markdown file signature match, and corrupt or stale caches fall back to rebuilding from the real files.
- Lesson: Scale work should stay local-first and disposable; a cache can make relaunch faster without becoming a second source of truth.

### 107. Larger desktop Notes canvas

- Problem: Side-by-side visual QA still showed the main Notes-like library opening closer to a utility window than Apple Notes' broad desktop editing canvas, with source and note columns feeling compressed.
- Fix: Increased the default presented window target, widened the source and note columns, widened note-table sizing, and expanded the toolbar search field while preserving the existing screen-clamping behavior for smaller displays.
- Lesson: Notes parity needs the first opened window to feel like the primary workspace; column polish is hard to judge while the whole canvas is undersized.

### 108. Larger Notes-like list typography

- Problem: After the main canvas was widened, the source list and note list still looked scaled down compared with Apple Notes, making hierarchy and selected-note emphasis weaker than the reference.
- Fix: Increased source-row height, source/group/count font sizes, note-list header size, group row height, note row height, and note title/snippet/meta font sizes. Slightly expanded note-cell padding so larger text has room without clipping.
- Lesson: Visual parity needs typography and row-density tuning after canvas tuning; larger windows make undersized list text more obvious.

### 109. Editor search match highlights

- Problem: Search results highlighted matches in the note list, but opening a result did not show the matching text in the editor, so search-to-edit felt less like Apple Notes.
- Fix: Added disposable editor-side search highlights for the active query. Highlights are tagged with a private attribute, cleared when search is cleared, and suppressed from dirty/autosave handling so Markdown serialization stays unchanged.
- Lesson: Search polish should stay visual and reversible; retrieval metadata must not leak into the local Markdown source of truth.

### 110. Larger Notes-like editor typography

- Problem: After the library canvas and lists were enlarged, the right editor still read slightly undersized against the Apple Notes reference, especially the title/body relationship.
- Fix: Added explicit library-editor typography metrics and increased the editor date/status, title, body, bold, italic, and code font sizes without changing the quick-capture editor theme.
- Lesson: The Notes-like library editor needs its own typography contract; quick capture and desktop review/editing should not be forced to share the same scale.

### 111. Multi-note drag preview count

- Problem: Multi-selected notes could be dragged to folders, but the drag preview did not clearly communicate that several Markdown notes were moving together.
- Fix: Added a Notes-like piled drag preview for note-list drags with a count badge for multi-note selections. The dragged payload remains the real Markdown file URLs, so folder drops and external file workflows keep the same local-first contract.
- Lesson: Batch interactions need visible feedback as well as working commands; count badges reduce destructive-action ambiguity without adding app-private drag models.

### 112. Background library indexing status

- Problem: Direct launch intentionally shows a lightweight note-list snapshot before the full Markdown library scan completes, but the note-list count looked final while background indexing was still running.
- Fix: Added a temporary `正在索引...` note-list count state during deferred full-library hydration. The shell remains fast, the first note still opens without focusing search, and the label returns to the normal count after the background snapshot is applied.
- Lesson: Performance work needs visible progress state; keeping launch asynchronous should not make the library feel silently incomplete.

### 113. Recent-search scope and single-read indexing

- Problem: Search indexing read each Markdown file twice, and the `最近` scope reused full-library search so unopened filesystem notes could appear as recent results. The assembled app bundle was also not signed as a whole, causing strict verification to fail.
- Fix: Centralized parsing of already-read Markdown text, added a recent-file search path that filters before ranking and limiting, and signed the final app bundle by unique certificate hash with an ad-hoc fallback. Added regression coverage for unopened files in recent search.
- Lesson: Local-first performance and correctness share the same boundary: read each source file once, then apply explicit scope membership before ranking; verify the final installed bundle rather than only the executable.

### 114. Native editable Markdown tables

- Problem: Table insertion still exposed raw Markdown pipes and separator rows in the editor, so the visible result remained far from Apple Notes even though the saved format was portable.
- Fix: Rendered Markdown table blocks as native AppKit grids, kept lossless Markdown serialization, and moved Tab navigation plus row/column insert/delete actions onto explicit cell metadata. Empty cells remain editable and serializable, table-end structural newlines no longer leak into saved Markdown, and note-list previews show readable cell text instead of pipe syntax. Added installed-app editing, autosave, restart, and visual verification plus regression coverage.
- Lesson: Rich local-first editing should hide storage syntax without replacing it; native presentation and explicit interaction metadata can sit on top of plain Markdown as long as round-trip behavior remains the contract.

### 115. Native link management and clean previews

- Problem: Rich links could be inserted but not managed afterward, and note-list previews still exposed raw `[label](url)` plus other Markdown markers instead of Apple Notes-like readable text.
- Fix: Added native link context actions for open, edit address, copy, and remove in both library and floating editors, plus pure Command-click opening and undo-aware floating-editor updates. Link labels remain unchanged while standard Markdown URLs update on disk. Preview generation now strips link, emphasis, code, heading, checklist, and list syntax through cached lightweight regular expressions, with a disposable search-index schema bump so stale raw previews rebuild automatically.
- Lesson: Notes-like rich editing does not require a proprietary document model; keep semantic attributes in the editor, plain Markdown on disk, and derived list previews cheap and disposable.

### 116. Local Finder and image paste

- Problem: Pasting Finder files into the rich editor still followed AppKit's transient attachment path, so pasted content could appear in memory without being copied into the local note library or serialized as portable Markdown.
- Fix: Routed standard `Cmd+V` through the Markdown editor, normalized Finder file URLs and clipboard images into shared local attachment storage, inserted native image/file previews, and saved stable relative Markdown links. Internal `Attachments` directories are now excluded from source navigation and note indexing.
- Lesson: Paste behavior must be verified through the installed app's real keyboard path; parser-only tests cannot prove that AppKit command routing reaches the local-first persistence layer.

### 117. Portable HTML and RTF paste

- Problem: Copying formatted content from a browser, TextEdit, or another notes app collapsed to plain text, so headings, emphasis, links, and lists were lost before they reached the Markdown document.
- Fix: Added a lightweight AppKit-backed HTML/RTF normalizer that maps headings, bold, italic, underline, strikethrough, links, bullets, numbering, and fixed-width runs into the existing rich Markdown model. Exact `Cmd+V` routing now inserts safe paragraph boundaries beside existing text, and rich text wins over incidental image flavors without changing Finder-file or pure-image paste.
- Lesson: Rich paste should reuse the system document parser for input and the existing Markdown codec for output; installed-app verification must include insertion beside existing text, autosave, and restart reload.

### 118. Persistent sidebar disclosure state

- Problem: Folder and Tags disclosure choices reset whenever the Notes-like library window or app reopened, making repeated navigation less predictable than Apple Notes.
- Fix: Persisted expanded/collapsed folder paths and folder/tag section state in lightweight preferences, restored them before the source list is built, and kept stored paths synchronized through folder rename and delete lifecycles. Cleaned the content-state visual fixture so weekday metadata is not duplicated by fixture text.
- Lesson: Navigation state belongs in tiny durable preferences, not the note index; persistence should preserve the user's hierarchy without adding filesystem reads to launch or source navigation.

### 119. Persistent resizable Notes workspace

- Problem: Required width constraints locked the source and note columns to their startup sizes, so the three-pane workspace could not be adjusted like Apple Notes and source visibility reset with each new window.
- Fix: Replaced locked widths with constrained native split-view dividers, kept the editor as the window-resize absorption column, and persisted source width, note width, and source-list visibility in lightweight preferences. Drag updates are coalesced before writing preferences, while window close still persists immediately. Added cross-window regression coverage and installed-app restart verification.
- Lesson: Workspace geometry should remain native and user-controlled; small preferences can restore layout without adding note reads, indexing work, or a second document model.

### 120. Silent recovery from stale recent notes

- Problem: The lightweight launch snapshot could contain a recently opened Markdown path that had since been removed outside Mudsnote, causing direct launch to block on an `无法打开笔记` warning before the full library snapshot arrived.
- Fix: Missing-file failures during asynchronous initial hydration now remove only the stale recent reference, rebuild the current lightweight rows, and continue loading the next note. Other load failures still surface normally, and recent-list construction remains free of synchronous metadata reads.
- Lesson: Fast launch snapshots must tolerate stale derived state; repair the disposable reference on confirmed `ENOENT` instead of turning an expected external-file change into a modal startup failure.

### 121. Durable iOS pending capture recovery

- Problem: A non-empty iOS pending queue encoded dates as ISO-8601 but restored them with the default decoder, and replay after a successful write could append the same memo twice if queue cleanup had been interrupted.
- Fix: Matched the queue decoder to its persisted format, automatically replayed queued captures, made coordinated Markdown writes idempotent with hidden markers, preserved those markers through Inbox actions without exposing them in memo text, and added App Store privacy declarations plus regression coverage.
- Lesson: A capture is only durable when restart recovery is both readable and safe to repeat; recovery metadata must survive user actions while remaining invisible in portable Markdown rendering.

### 122. Coordinated iOS library snapshots and Inbox actions

- Problem: The iOS reader recursively scanned the same folder several times from its main-actor refresh path, reported only the 24 recent files as the total note count, and rewrote Inbox actions from a potentially stale UI snapshot that could discard external or iCloud appends.
- Fix: Added one file-store actor inventory for Inbox, exact Markdown counts, recent files, attachments, and conflicts, then made delete, pin, and tag coordinate a fresh read-modify-write against the current Inbox. Added large-library and external-append regression coverage.
- Lesson: Local-first UI state is a view of the filesystem, not an authority; inventory once off the UI actor and re-read coordinated content immediately before destructive mutations.

### 123. Bounded and type-safe iOS attachments

- Problem: Photo imports always used a `.jpg` suffix regardless of their real bytes, individual and combined attachments were unbounded, and repeated failed writes could grow the base64 pending queue without a cap.
- Fix: Detect image content with ImageIO and UTType, enforce attachment count and image/audio/draft size limits before persistence, preflight file sizes before loading imports, and cap pending queue items plus encoded attachment volume. Queue rejection now explicitly keeps the current draft open instead of implying that another pending item made it durable.
- Lesson: Attachment safety needs defense at import, draft preparation, and recovery persistence; a queued-state message is valid only when the current capture actually reached durable storage.

### 124. Recoverable iOS folder authorization

- Problem: A malformed bookmark surfaced an opaque Foundation error, and restored bookmarks were accepted without checking that the target still existed and was a directory, leaving moved, removed, or revoked folders stuck in an unclear failure state.
- Fix: Classify bookmark corruption, unavailable targets, and non-folder selections, validate reachability before accepting restored access, clear stale in-memory roots on failure, and provide both reselect and clear-old-authorization actions in the recovery screen.
- Lesson: A security-scoped bookmark is only a locator and permission hint; every launch must validate the current resource and keep an explicit path back to folder selection.

### 125. Honest iOS integration scope

- Problem: The main app compiled a `ShareExtensionReference` string describing a future extension even though no Share Extension target or usable share-sheet flow existed.
- Fix: Removed the dead placeholder and its Xcode project references; the first commercial scope now explicitly consists of the app, Quick Capture widget, deep links, and App Intents.
- Lesson: Release scope should describe shipped capabilities only; future integration notes belong in product planning, not in the production binary.

### 126. Bilingual iOS String Catalog

- Problem: The iOS app mixed hard-coded English and Chinese, while dynamic status, recovery, attachment, and transcription strings bypassed SwiftUI localization entirely.
- Fix: Added a shared English and Simplified Chinese String Catalog to both App and Widget targets, standardized source copy on English, localized dynamic strings with stable format keys, and added runtime bundle coverage for Chinese lookup and formatted limits.
- Lesson: Localization must include non-view state and error paths; translating only SwiftUI literals leaves the most important recovery messages inconsistent.

### 127. Scrollable accessibility onboarding

- Problem: At the largest accessibility Dynamic Type size, the fixed onboarding stack compressed its title, explanation, requirements, and button into truncated single-line fragments.
- Fix: Added a dedicated scrollable accessibility-size layout, preserved the standard centered composition at normal sizes, allowed requirement rows to grow vertically, and kept the primary folder action reachable.
- Lesson: A screen that technically uses semantic fonts can still fail Dynamic Type; verify the maximum category on the installed app and provide scroll rather than allowing layout compression.

### 123. Nonblocking uncached note selection

- Problem: Cache hits and adjacent prefetch made common navigation fast, but selecting an uncached Markdown note still called `String(contentsOf:)` on the main thread; a large file could freeze the Notes-like window and a slower earlier selection could race a later one.
- Fix: Visible-window cache misses now show a lightweight title/date shell, load Markdown in a cancellable user-initiated task, and apply results only when their generation and selected path are still current. Active selection cancels lower-priority adjacent prefetch, while hidden test windows and deterministic visual-QA selection retain synchronous behavior.
- Lesson: Notes-grade navigation needs latest-request-wins scheduling around the existing bounded cache; derived prefetch must never compete with or overwrite the user's active selection.

### 125. Nonblocking note-list thumbnail decoding

- Problem: The note list bounded image dimensions, reused cells, and cached decoded thumbnails, but the first cache miss still ran ImageIO decoding while AppKit configured the row. Opening or scrolling through image-heavy notes could therefore spend decode time on the main thread.
- Fix: Visible library windows now deduplicate thumbnail requests by standardized path, decode them on a utility task, preserve both positive and negative cache entries, and reload only rows still referencing the completed image. Closing the window cancels outstanding work, while hidden test windows retain deterministic synchronous loading.
- Lesson: A window's first layout can occur before `isVisible` becomes true, so presentation intent must be recorded before `showWindow`; visibility alone is not a reliable boundary for keeping first-frame I/O off the main thread.

### 126. Incremental Markdown search-index refresh

- Problem: The persistent search index skipped all Markdown reads only while every file signature matched. Editing one note invalidated that equality check and reparsed the entire library even though nearly every cached entry was still current.
- Fix: Index refresh now reuses unchanged entries from the same-root in-memory or disk snapshot by standardized path and modification-date-plus-size signature, reparsing only added or changed Markdown files while naturally dropping removed paths. Added regression coverage proving a one-file change in a three-note library performs one content read through both memory and relaunch-style disk refresh paths.
- Lesson: A disposable filesystem index should validate the whole namespace but rebuild only the changed records; snapshot invalidation does not need to imply full content rehydration.

### 127. Notes-like macOS menu commands and new-note state

- Problem: The desktop app had no deliberate native main-menu structure, the status-item menu misleadingly displayed `Command-N` for quick capture, and creating an unsaved blank library note could still show the no-selection overlay with disabled editing tools. Menu dismissal could also restore focus to the list instead of the new title.
- Fix: Added a compact native app/File/Edit/View/Window menu with responder-chain editing commands, `Command-N` library note creation, `Command-F` library search focus, sidebar toggling, settings, close, minimize, and zoom. New unsaved notes now have an explicit editing state, current-date header, hidden no-selection overlay, enabled tools, and next-run-loop title focus without opening the quick-capture window.
- Lesson: A blank document is not an empty selection. Native command routing and explicit document state must agree, or a visually correct editor still feels inert after a standard shortcut.

### 128. Stable full-library index for scoped search

- Problem: Searching inside a folder rebuilt the search index with that folder as the root and replaced the persisted full-library snapshot. Returning to All iCloud then rescanned the whole library. Inbox and tag search also applied their scope after the global result limit, so valid scoped matches could disappear behind higher-ranked notes elsewhere.
- Fix: Added directory, exact-tag, and Inbox search APIs that filter full-library index entries before ranking and limiting. Library scopes now use those APIs instead of alternate index roots or post-limit filtering, preserving the full snapshot in memory and on disk while returning the correct top results within each scope.
- Lesson: Search scope is a query predicate, not an index ownership boundary. Keep one authoritative local-library snapshot and apply scope before ranking so performance and result completeness reinforce each other.

### 129. One-validation active search sessions

- Problem: Even after preserving one full-library index, every debounced search-field query still enumerated the library and reread every file signature before scoring. Fast typing therefore repeated the same filesystem validation for each accepted character, and `Command-F` could lose search focus when menu tracking ended.
- Fix: Added immutable `NoteSearchSession` snapshots that validate the full index once, then serve all-notes, recent, directory, exact-tag, and Inbox queries entirely in memory across character changes and scope switches. The library releases the session when search clears and invalidates it after saves, deletes, restores, folder mutations, or moves. Search focus is reasserted on the next main-loop turn after native menu dismissal.
- Lesson: Search freshness and query evaluation have different lifetimes. Validate once at session entry, invalidate on authoritative mutations, and keep interactive ranking free of repeated filesystem work.

### 130. Event-driven external Markdown refresh

- Problem: Markdown files edited, created, moved, or deleted outside Mudsnote stayed invisible until the user changed source scope, cleared search, or restarted the app; an active search session could therefore remain stale.
- Fix: Added a recursive, coalesced FSEvents monitor for configured note roots. External Markdown changes now invalidate the active search session, refresh list metadata and source counts, and reload a clean selected note without polling. Mudsnote records its own save/move/delete paths briefly so autosave events do not cause a second editor reload or move the caret.
- Lesson: A local-first editor should react to filesystem events rather than poll, but it must distinguish its own writes from external ones or correctness work becomes an interaction regression.

### 131. Reference-scale Notes library

- Problem: The visual harness downscaled Mudsnote's `1420x860` window beside a `931x623pt` Apple Notes reference, making oversized columns, rows, and typography look deceptively close; at native point size the app still felt substantially larger than the earlier preferred version.
- Fix: Restored a compact `1080x720` default shell, rebalanced the source/list columns to `250/250pt`, reduced source and note rows to `36/76pt`, returned list and editor typography to native Notes-like sizes, narrowed editor/search insets, and retained the approved no-rim toolbar groups. Added a one-time layout-scale migration so stored `320/304` pane widths cannot re-expand the new shell.
- Lesson: Visual parity must compare both normalized screenshots and native point geometry. Scaling a larger implementation down for presentation can hide the exact size regression the user experiences.

### 132. Persistent Notes workspace frame

- Problem: Mudsnote remembered source/list divider widths but forced the main window back to the centered default size on every launch, unlike a normal Notes workspace.
- Fix: Persisted the library window position and size through the existing lightweight frame model, coalesced move/resize notifications before writing, restored the frame across launches, clamped stale frames back onto the nearest visible display with the current minimum size, and kept canonical visual QA isolated from personal window state.
- Lesson: Window geometry is part of desktop document state. Persist it cheaply, but keep deterministic visual tests and offscreen-display recovery as explicit boundaries.

### 133. Inline folder creation and quiet saves

- Problem: New Folder opened a modal prompt, and normal saves could unexpectedly reveal the Markdown file in Finder.
- Fix: Added `Shift-Command-N`, inserted an editable folder row directly in the source list with Return/Escape behavior, and removed automatic Finder reveal from saves and preferences while retaining the explicit Finder command.
- Lesson: Library organization should stay in context, and persistence should remain quiet unless the user explicitly requests a filesystem action.

### 134. Inline folder rename

- Problem: Folder creation was inline, but Rename Folder still opened a modal alert and broke the source-list workflow.
- Fix: Unified folder creation and rename under one inline edit state. Rename now replaces the original row in place, preserves hierarchy and parent capture, supports native IME input, commits with Return or focus loss, and cancels with Escape.
- Lesson: Create and rename are two operations on one list-editing primitive; sharing that primitive keeps focus, error recovery, and filesystem behavior consistent.

### 135. Quiet blank editor state

- Problem: The empty-note visual fixture still rendered a centered “Select or create a note” overlay even though a blank note was selected, unlike Apple Notes' quiet editor canvas.
- Fix: Removed the custom editor placeholder layer and its repeated state updates from note loading, typing, saving, navigation, and removal paths. Empty notes and no-selection states now keep the editor canvas blank.
- Lesson: A document editor does not need instructional copy in its primary canvas; removing non-native state is both more faithful and cheaper than maintaining visibility rules for it.

### 136. Source-list keyboard continuity

- Problem: Source rows changed scope with the mouse, but focus returned to the note table and Up/Down could not continue through folders like Apple Notes.
- Fix: Added a focusable source-button responder that routes both raw arrow events and AppKit `moveUp:`/`moveDown:` commands through one visible-row navigation path. Source actions now reclaim focus after their scope reload completes without drawing an extra focus ring.
- Lesson: Desktop list navigation should be owned by the action's final responder state, not by mouse-event timing; one command boundary keeps accessibility, keyboard, and pointer activation consistent.

### 137. Source hierarchy keyboard navigation

- Problem: Up/Down moved across visible source rows, but nested folders still required disclosure-button clicks and offered no Apple Notes-style hierarchy navigation.
- Fix: Added Left/Right responder commands that reuse the persisted folder disclosure model. Right expands a collapsed folder, then enters its first child; Left returns to the parent or collapses an expanded folder while restoring focus by URL after row reconstruction.
- Lesson: Hierarchy navigation should operate on the authoritative folder rows and reacquire rendered controls after mutation; retaining a view across a disclosure rebuild is both fragile and unnecessary.

### 138. Notes-style paragraph format menu

- Problem: The `Aa` menu exposed only H1 and treated an already active heading as a toggle back to body, so it was neither a complete nor stateful paragraph-style chooser.
- Fix: Added H1, H2, H3, Body, checklist, bullet, and numbered paragraph styles alongside inline formatting, grouped them like a native format menu, displayed the active style, and made menu paragraph commands idempotent while preserving toggle semantics for dedicated toolbar actions.
- Lesson: A style chooser and a shortcut toggle are different commands. Sharing rendering primitives is useful, but their interaction semantics must remain explicit.

### 139. Native inline folder field editor

- Problem: The inline folder row used a standalone `NSTextView`, so it never participated in AppKit's shared field-editor lifecycle and first-input replacement could race with focus, especially when an input method began marked-text composition.
- Fix: Replaced it with a single-line `NSTextField`, select the default name only after its window field editor exists, and moved Return, Escape, and focus-loss handling onto `NSTextFieldDelegate`.
- Lesson: Native single-line renaming should use the platform field-editor contract; input methods reveal responder timing bugs but are not the source of them.

### 140. Notes-style link sheet

- Problem: Link insertion and editing used blocking `NSAlert.runModal()` prompts with only a URL field, unlike Notes' window-attached Link To and Name workflow.
- Fix: Added a shared two-field link sheet for library and floating editors, destination-gated confirmation, Return/Escape handling, selected-text name defaults, editable link labels, and focus restoration after dismissal.
- Lesson: Reference-app interaction should be measured directly. Notes uses a window-modal sheet rather than a popover, and preserving that distinction keeps other note windows responsive.

### 141. Notes-style list sorting options

- Problem: The list-options menu led with a disabled display-mode row, ordered grouping before sorting, and omitted Notes' creation-date sort; visible row dates were always edit dates.
- Fix: Matched the core Notes menu hierarchy with Sort By first and Group By Date second, added persistent creation-date sorting and grouping, and made row dates follow the active date basis.
- Lesson: A sort mode is also a presentation contract. Group headers and row metadata must use the same date, and creation metadata should ride the existing indexed file-attribute read instead of adding another scan.

### 142. Native macOS 26 chrome and complete table edge

- Problem: Toolbar groups still simulated material with flat CALayer fills, the source sidebar read as part of the flat split background, and a 100% native text-table width clipped its trailing border.
- Fix: Replaced custom toolbar capsules and circular controls with `NSGlassEffectView`, presented the source list as an independent dark sidebar-material surface with a native rounded boundary, preserved the collapsed list-first layout, and reserved a fractional table-layout inset so the right stroke remains drawable.
- Lesson: Native material should own its rendering instead of being approximated by static alpha fills. Full-width AppKit text blocks also need a small paint allowance because their border is drawn at the layout boundary.

### 143. Full-height native sidebar region

- Problem: The rounded sidebar began below the titlebar, leaving traffic lights and source toolbar icons on the shared window background instead of inside the independent Notes-style region.
- Fix: Migrated the three-pane root to `NSSplitViewController`, represented the source pane with a full-height `NSSplitViewItem.sidebar`, the note list with a content-list item, and constrained source rows to the sidebar safe area. Collapse now uses the native split item while preserving stored widths and tracking separators.
- Lesson: A full-height sidebar is a window-structure decision, not a corner-radius adjustment. The titlebar participates only when AppKit owns the sidebar item and the window uses full-size content layout.

### 156. Quiet save timestamps and native collapse/menu behavior

- Problem: Draft saves reused the editor status area for transient save messages, the sidebar chrome changed outside the collapse transaction, the unused list ellipsis remained visible, and menu buttons opened during mouse-down with a left-biased anchor.
- Fix: Kept save progress out of editor status text while retaining post-save file timestamps in the library, synchronized sidebar chrome and title movement with the native split collapse animation, removed the ellipsis from the default toolbar, and restored normal AppKit click-release menu activation with a centered lower-edge anchor.
- Lesson: Persistence feedback should not displace document metadata, and titlebar state changes need to participate in the same animation and event lifecycle as the pane they represent.

### 157. Background Recently Deleted snapshots

- Problem: Opening Recently Deleted parsed trashed Markdown synchronously, and source-count refreshes separately walked the trash directory on the main thread.
- Fix: Added a bounded in-memory trash snapshot, hydrated and validated it alongside the normal library snapshot off the main actor, and updated it atomically during trash, restore, and permanent-delete commands.
- Lesson: Every navigation scope must obey the same snapshot-first contract; a single exceptional filesystem-backed scope can still make the whole sidebar feel blocked.

### 158. Snapshot-first trash keyboard search

- Problem: Typing in Recently Deleted searched asynchronously, but keyboard commands that flushed the debounce could synchronously reopen and parse every trashed Markdown file.
- Fix: Keyboard flushes now filter the in-memory trash snapshot immediately by title, preview, and tags, then launch the existing detached full-text search to replace that provisional result.
- Lesson: A debounced background search still needs a nonblocking flush path; keyboard immediacy and complete eventual results are separate phases.

### 159. Snapshot-first initial keyboard search

- Problem: Pressing Return or an arrow key before the first search debounce completed could synchronously create and validate the full search session on the main thread.
- Fix: When no reusable search session exists, keyboard flushes now filter the loaded scope snapshot immediately and schedule detached indexed search; established sessions continue using their complete in-memory ranking synchronously.
- Lesson: The first interaction needs a cache-backed fast path even when steady-state search is already optimized.

### 160. Native View-menu list options

- Problem: Removing the unnecessary toolbar ellipsis also removed the only visible route to note sorting and date grouping, leaving tested commands unreachable to users.
- Fix: Added Sort By and Group By Date to the native View menu, routed them through the active library controller, and used AppKit menu validation to keep checkmarks synchronized with persisted or live window state.
- Lesson: Removing chrome must not orphan useful commands; macOS menus are the correct low-noise home for secondary list presentation options.
- Follow-up: Folder deletion now remaps every contained note into the trash snapshot immediately, preserving Recently Deleted counts under the snapshot-first architecture.

### 161. Reference-scale default library window

- Problem: The default `1080x720pt` workspace remained materially larger than the supplied Apple Notes reference at roughly `931x623pt`, matching the reported oversized-window regression.
- Fix: Tightened the default library window to `940x630pt` and the safe minimum to `904x560pt`, retained the `220/200pt` source/list proportions, and migrated only frames that exactly matched either previous default while preserving their center.
- Lesson: Matching control metrics inside an oversized shell is not enough; default window geometry is a first-order fidelity signal, but migration must not overwrite intentional user resizing.

### 162. Immediate list metadata after autosave

- Problem: Successful autosave refreshed the editor timestamp and source snapshot, but the visible note row kept its old title, preview, and date until another navigation or filesystem refresh.
- Fix: After save, project the current scope directly from the updated in-memory snapshot, rebuild sorting/grouping while preserving selection, refresh counts, and use detached search refresh when a query is active.
- Lesson: Snapshot correctness must reach every visible projection immediately; persisting data without updating the list makes autosave appear unreliable even when the file is correct.

### 163. Background source-count aggregation after save

- Problem: Immediate list projection after autosave also rebuilt folder, tag, and Inbox counts for up to 10,000 notes on the main actor.
- Fix: Kept note rows immediate, moved source-count index aggregation to a cancellable utility task, and published counts only when its generation and folder-path snapshot still match the current window.
- Lesson: A fast visible projection can still hide an expensive secondary projection; list metadata and aggregate navigation counts need separate scheduling budgets.

### 164. Single native sidebar edge

- Problem: The rounded source sidebar drew its own `1pt` outline on top of the native sidebar item's boundary, leaving doubled traces along the top and left edges.
- Fix: Removed the custom layer border while retaining the `24pt` clipping radius, darkened sidebar material, and AppKit-owned pane separation.
- Lesson: A native full-height sidebar should have one edge owner; custom material may shape and tint the surface without redrawing AppKit's structural boundary.

### 165. Notes-matched list insets

- Problem: In the collapsed state, note-group titles and row text began too far left while the selected background used a looser leading edge than Apple Notes, making the `200pt` list pane feel visually off-center.
- Fix: Matched the state-specific reference with a `20pt` group-title inset, `15pt` selected-row leading inset, `40pt` note-content baseline, and quieter bounded separators while preserving the established pane width and scrollbar clearance.
- Lesson: Once shell proportions are stable, list fidelity depends on independently measuring headings, selection shapes, text baselines, and separators rather than shifting the entire table as one block.

### 166. Shared editor reading edge

- Problem: The editor title and body appeared several points farther from the pane divider than Apple Notes because the `24pt` outer inset and the text view's additional `4pt` container inset accumulated only for body text.
- Fix: Tightened the shared editor inset to `22pt` and the body text-container inset to `2pt`, placing the title near `23pt` and body near `24pt` while preserving the previously calibrated vertical rhythm and full-width date centering.
- Lesson: Rich editor alignment must account for both view geometry and TextKit padding; matching only the outer stack leaves title and body on visibly different reading edges.

### 167. Reference-width source sidebar

- Problem: The expanded source sidebar remained `220pt` wide while the Apple Notes reference measured about `212pt`, leaving the entire left region and its selected rows visibly oversized.
- Fix: Tightened the default/minimum source pane to `212pt`, its inset rows to `184pt`, and the consistent minimum window width to `896pt`. Added a version-6 migration that replaces only exact stored `220/200pt` pane defaults while preserving custom widths.
- Lesson: Pane fidelity needs both a measured default and a conservative migration; changing constants without migrating untouched persisted geometry leaves existing users on the obsolete layout.

### 168. Reference-height editor title

- Problem: The editor title still sat visibly too low because the date row retained `34pt` of additional spacing, a value derived from a privacy-blurred comparison that obscured the actual title edge.
- Fix: Used the supplied clear Apple Notes crop to reduce date-to-title spacing to `8pt`, moving title and body up `26pt` while leaving the centered date and toolbar unchanged. The resulting title top is within roughly `3pt` of the clear reference.
- Lesson: Blurred content can validate broad structure but not text baselines; visible typography must be calibrated from an unblurred state-matched reference.

### 169. Compact source-list rhythm

- Problem: Source rows remained `36pt` high with `1pt` inner and `6pt` cross-stack spacing, producing `37–42pt` center distances while Apple Notes uses roughly `32–33pt`.
- Fix: Reduced source rows to `32pt`, removed incidental inner/cross-stack gaps, and retained only deliberate `4pt` spacing after the iCloud heading plus `6pt` before Tags. Added a root-stack identity and tests for the exact spacing contract.
- Lesson: Sidebar density should come from a zero-gap row rhythm with explicit semantic group breaks, not uniform stack spacing that silently compounds across nested stacks.

### 170. Reference-height note groups

- Problem: Date-group rows still occupied `54pt`, placing group headings about `12pt` and the first note card about `9pt` below their Apple Notes positions in both expanded and collapsed states.
- Fix: Reduced group rows to `45pt` and increased the title bottom inset to `15pt`, independently aligning the heading baseline and following card while preserving their breathing room.
- Lesson: A section header's row height controls following content while its internal bottom inset controls the label; both must be measured separately to align the complete list rhythm.

### 171. Notes-ordered toolbar spacing

- Problem: A flexible spacer sat directly after New Note, pushing the editor tools toward Search and leaving roughly twice the Apple Notes gap between the primary action and formatting group.
- Fix: Reordered the native toolbar to New Note, fixed space, editor tools, flexible space, then Search. Added an exact default-order regression contract while keeping share and ellipsis controls absent.
- Lesson: Toolbar spacing semantics matter as much as item dimensions; fixed space expresses local grouping, while flexible space belongs between command clusters that should occupy opposite sides.

### 172. Reference-width toolbar search

- Problem: The toolbar search field occupied `210pt` inside a `230pt` wrapper, roughly `50–70pt` wider than the Apple Notes reference and needlessly compressing the toolbar's central breathing room.
- Fix: Reduced the native search field to `160pt` and its wrapper to `180pt` while preserving the `32/36pt` field/wrapper heights, search behavior, focus handling, and responsive toolbar layout.
- Lesson: Search prominence should come from placement and native affordance rather than excess width; horizontal and vertical control metrics need independent tuning.

### 173. Higher editor content origin

- Problem: The editor title still read lower than the supplied clear Apple Notes reference even after the date-to-title gap was corrected.
- Fix: Reduced the editor stack's safe-area top inset from `18pt` to `12pt`, moving the date, title, and body upward together while preserving their calibrated internal spacing and reading edge.
- Lesson: Once internal title rhythm is correct, vertical alignment should be adjusted at the shared content origin so date, title, body, and caret remain coherent.

### 174. Reference-aligned source toolbar

- Problem: In the expanded library, Add Folder and Sidebar Toggle sat roughly `11–15pt` left of their Apple Notes positions; adding a separate spacer item caused toolbar overflow.
- Fix: Replaced the native Add Folder item body with a `68pt` wrapper whose `30pt` button is trailing-aligned, shifting both source controls into the measured reference positions without adding another toolbar item. Tightened the five-button editor-tools group from `184pt` to `155pt` with `31pt` button tracks, matching the reference and preserving toolbar capacity.
- Lesson: Pane-local alignment should be expressed inside an existing toolbar item when possible; adding invisible toolbar items changes overflow behavior even when their apparent width is reclaimed elsewhere.

### 175. Reference-aligned collapsed toolbar

- Problem: In the collapsed library reference, Sidebar Toggle remained about `4pt` left of Apple Notes and the list title about `2.5pt` left, despite the expanded toolbar being aligned.
- Fix: Kept the expanded toggle unchanged, wrapped only the collapsed `30pt` glass control in a trailing-aligned `34pt` item, and calibrated the existing collapsed list-title offset to `-58pt`. The compact comparison now places both controls within roughly `2–2.5pt` of the reference.
- Lesson: Expanded and collapsed toolbar states have different AppKit item geometry; small state-specific wrappers are safer than changing shared item widths or introducing zero-width spacers.

### 176. Rendered-width source sidebar

- Problem: The logical `212pt` source-column default rendered roughly `10pt` wider than Apple Notes once AppKit's native sidebar geometry was included, and its `184pt` rows remained about `4pt` wider than the reference.
- Fix: Set the logical source default/minimum to `205pt`, source rows to `180pt`, and the trailing source inset to `11pt`. Added layout-scale migration version 7, which replaces only exact stored `212/200pt` defaults while preserving custom pane widths.
- Lesson: Native sidebar fidelity must be measured from the rendered divider rather than assuming the split-item width constant equals the visible outer width.

### 177. Stable editor title rhythm

- Problem: The editor title could render too far below the date because the vertical stack's default gravity-area distribution was free to place surplus height between arranged views.
- Fix: Set the editor stack distribution explicitly to `.fill`, keeping the date and title at their measured `20pt + 8pt` rhythm while the body container absorbs remaining height.
- Lesson: Notes-like top alignment needs an explicit stack distribution; spacing constants alone do not prevent AppKit from reallocating flexible space.

### 178. Immediate source snapshot validation

- Problem: Source navigation painted its cached snapshot immediately but imposed an additional fixed `80ms` wait before validating the filesystem. Under concurrent I/O this amplified tail latency and made the background-refresh regression intermittently exceed its deadline.
- Fix: Replace the fixed delay with one cooperative `Task.yield()`. Existing cancellation and generation guards still coalesce obsolete validations, while the current validation starts as soon as the executor can schedule it.
- Lesson: Generation-based cancellation is the correct coalescing boundary here; a fixed debounce adds latency without improving correctness.

### 179. Notes-library accessibility semantics

- Problem: Toolbar icons had accessibility labels, but the three-pane workspace did not consistently name its source pane, note list, search scope, title, body, and modification date. Source counts were also exposed as separate text elements, producing repetitive VoiceOver navigation.
- Fix: Added stable accessibility labels to the core library controls, merged each source count into its source button's accessibility value, and removed the duplicate visual count label from the accessibility tree.
- Lesson: A native-feeling Notes clone needs a concise semantic hierarchy as well as matching pixels; decorative metadata should not become separate navigation stops when it belongs to an actionable row.

### 180. Stateful folder disclosure names

- Problem: Folder disclosure arrows exposed only the generic description "展开或折叠文件夹", so VoiceOver users could not tell which folder or action an arrow represented.
- Fix: Each disclosure button now names its concrete folder and current action, for example "展开 Projects" or "折叠 Projects"; rebuilt rows naturally refresh the name with disclosure state.
- Lesson: Hierarchy controls need object-specific, stateful actions rather than generic icon descriptions.

### 181. Installed Notes-library smoke harness

- Problem: The roadmap required installed-app workflow evidence, but macOS verification relied on unit tests, packaging, and visual capture; there was no repeatable isolated smoke for the real Notes window.
- Fix: Added `scripts/library_smoke.sh`. It launches `/Applications/Mudsnote.app` with an isolated temporary store, creates a note through `Command-N`, edits title/body through Accessibility values, verifies exact autosaved Markdown, and confirms toolbar search filters an unrelated fixture note.
- Lesson: Installed UI smoke must avoid the active input method and user data. `AXValue` provides deterministic text entry under Chinese input methods, while isolated store arguments keep the real library untouched.

### 182. Native delete and restore menu workflow

- Problem: Delete and restore worked through row/context actions, but the main File menu did not expose those core note lifecycle commands, and the installed-app smoke stopped before trash behavior.
- Fix: Added context-validated "移到最近删除" and "恢复笔记" File-menu commands without adding toolbar chrome. Extended `library_smoke.sh` to select the search result, delete it through the installed app menu, verify the isolated Trash file, enter Recently Deleted, restore through the menu, and verify the original path returns.
- Lesson: Core lifecycle commands belong in the native menu as well as context menus; they improve keyboard/menu discoverability and provide a stable end-to-end verification path.

### 183. Native move-to-folder menu workflow

- Problem: Moving notes was available through contextual actions, but the main File menu lacked the command and the installed-app smoke did not prove the move lifecycle.
- Fix: Added a state-validated "移到文件夹" File submenu that dynamically reuses the library controller's current folder targets. Extended `library_smoke.sh` to move the restored smoke note into an isolated folder and verify the exact filesystem transition.
- Lesson: Dynamic native menus should reuse the same target objects and handlers as contextual actions so availability, hierarchy, and behavior cannot drift between entry points.

### 184. Higher editor content baseline

- Problem: The clear Apple Notes crop still placed the editor title slightly higher than Mudsnote after the earlier safe-area adjustment.
- Fix: Reduced the editor stack's safe-area top inset from `12pt` to `6pt`, moving the date, title, and body upward together while preserving the calibrated date-to-title and title-to-body spacing.
- Lesson: Once internal editor rhythm is stable, residual vertical mismatch should be corrected at the shared content origin rather than by distorting the spacing between text elements.

### 185. Installed attachment lifecycle smoke

- Problem: Attachment insertion and rendering had strong unit coverage, but the packaged-app smoke did not prove that a real Finder file could pass through paste, local storage, Markdown serialization, UI rendering, and app relaunch.
- Fix: Extended `library_smoke.sh` to paste a PDF into the moved smoke note, verify the copied `Attachments/yyyy/mm` file and portable relative Markdown link, assert the rendered editor object and note-list attachment indicator through Accessibility, relaunch `/Applications/Mudsnote.app`, and assert the saved attachment renders again.
- Lesson: Installed attachment evidence must cover both durable filesystem state and observable native UI state; either side alone can miss a broken serialization or rendering boundary.

### 186. Snapshot-backed folder disclosure and collapsed-toolbar repair

- Problem: Expanding or collapsing a source folder synchronously rebuilt the hierarchy with recursive `contentsOfDirectory` calls on the main thread. The required collapsed-state visual check also exposed the note-list title overlapping the sidebar button because the old `-58pt` offset no longer matched the current toolbar geometry.
- Fix: Split the folder hierarchy into a complete background-loaded tree snapshot and an in-memory visible-row projection, so disclosure changes no longer touch the filesystem. Added a regression test that proves disclosure uses the loaded snapshot until an explicit refresh. Recalibrated the collapsed title offset to `-7pt` and added a geometric non-overlap assertion.
- Lesson: Navigation disclosure should be a pure projection of loaded state, and compact-toolbar alignment needs intersection assertions in addition to fixed-value checks and screenshots.

### 187. State-matched compact typography and higher editor title

- Problem: Collapsed QA selected a different note/date grouping from the Apple Notes reference, so typography evidence was not trustworthy. The compact title and group labels remained oversized, list previews could clip without an ellipsis, and the editor title still sat slightly low relative to its date.
- Fix: Added a deterministic collapsed-reference fixture, tightened the collapsed title offset and compact header/group typography, preserved tail truncation in highlighted attributed strings, and reduced date-to-title spacing from `8pt` to `4pt` without moving the date row.
- Lesson: Visual parity needs deterministic content state as well as matching window geometry; semantic row spacing should be adjusted independently when only one element needs to move.

### 188. Reference-scaled source typography

- Problem: Source-list labels, section headings, and folder symbols remained visibly larger and heavier than Apple Notes even though the pane width and `32pt` row rhythm were already aligned.
- Fix: Used Vision OCR on equal-scale screenshots to measure the mismatch, then reduced source labels to `13.5pt` regular, section headings to `12pt`, and symbols to `15pt` while preserving row geometry and counts.
- Lesson: Typography should be calibrated independently from container geometry; equal row heights can still look oversized when text width and weight are off by more than ten percent.

### 189. Scroll-safe hover and bounded note cards

- Problem: Scrolling under a stationary pointer could leave every traversed note row painted with the hover background, and long selected-note titles could draw beyond the gold card's right edge.
- Fix: Made the table own one weak hovered-row reference, reconcile it from the current pointer and visible table rect on every clip-view scroll, and clear the prior row before activating another. Reduced text compression resistance and reserved a tested `10pt` text inset inside the selected-card trailing edge so long titles and previews truncate in bounds.
- Lesson: Tracking-area enter/exit events are not a sufficient state model during scrolling; reusable rows need table-owned pointer reconciliation, and text geometry must be constrained against the visible selection surface rather than only the cell edge.

### 190. Nonblocking cached-note validation

- Problem: Returning to an already cached note still synchronously read its filesystem modification date on the main thread before painting the editor. Slow or contended storage could therefore stall keyboard navigation even though the note content and rendered body were already in memory.
- Fix: Cache hits now paint immediately, then validate the file modification date and reload stale Markdown in a detached utility task. Selection generation, selected-path, cancellation, and dirty-editor guards prevent delayed validation from overwriting a newer note or unsaved edits.
- Lesson: A memory-cache hit is only interaction-safe when every freshness check on that path is asynchronous; stale-result protection must cover validation and reload as one operation.

### 191. Reference-aligned note-card width

- Problem: Equal-scale expanded and collapsed comparisons showed that unthumbnailed note rows kept their text stack near intrinsic width instead of filling the card. Dates, previews, and folder names therefore truncated despite available space, while the selected card began about `5pt` too far right and extended too close to the scrollbar.
- Fix: Made the horizontal row stack use fill distribution with a low-hugging text column, then aligned the selected surface to `10pt` leading and `31pt` trailing insets. Shifted note text and separators `5pt` left and retained a measured `10pt` text-to-selection trailing gap after AppKit stack adjustment. Added a real-layout width and clipping regression.
- Lesson: Compression resistance prevents overflow, but it does not make a short intrinsic-width stack consume free space; Notes parity needs both expansion policy and independently measured card/text boundaries.

### 192. State-matched editor content origin

- Problem: The deterministic collapsed fixture showed the same `感悟` title about `25px` high and `12px` left of Apple Notes at `2x`, despite older clear-crop calibrations suggesting the shared editor origin was already aligned.
- Fix: Re-measured the current installed app against the state-matched `304x292pt` reference, then moved the editor stack top inset from `6pt` to `18pt` and its horizontal inset from `22pt` to `28pt`. The resulting title bounds are `x=459–546, y=196–238px` versus Apple Notes' `x=459–543, y=197–238px`, while the internal date/title/body spacing remains unchanged.
- Lesson: Shared editor origin changes must be driven by current, deterministic state-matched captures; older crops with different window state can accumulate apparently reasonable adjustments into a visible overcorrection.

### 193. Pixel-matched list section rhythm

- Problem: Direct inspection of the original `2x` collapsed captures showed that the previous scaled montage misrepresented list geometry: the selected card was actually `5pt` too far left, its top edge extended `2pt` too high, and later group titles sat about `13pt` too high inside otherwise correctly sized rows. The three metadata lines were also vertically compressed.
- Fix: Measured original pixels instead of the presentation montage, restored the `15pt` card and `40pt` text starts, set the trailing card inset to `22pt`, and used asymmetric `6/4pt` top/bottom selection insets. Later group labels now use a `2pt` bottom inset while the first remains `15pt`; note metadata uses `2.5pt` row spacing with `4.5/7.5pt` content insets. Apple Notes and Mudsnote now share the exact selected-card bounds `30,214–355,349px` at `2x`, and the later group title begins at the same `y=418px`.
- Lesson: Measure geometry in the original backing-scale images, not a rescaled comparison canvas. First and subsequent section headings can require different placement even when their row heights are identical.

### 194. Reference-content-normalized Notes geometry

- Problem: The checked-in Apple Notes references contained a uniform `5pt` black screenshot margin, while Mudsnote captures contained only window content. Comparing those different origins produced systematic `5pt` offsets and left long list titles too close to the selected card's right edge.
- Fix: Normalize built-in references before comparison and record the crop metadata. Adopt the resulting `921x613pt` canonical window, `200/200pt` source/list widths, corrected collapsed list/editor origins, bounded note text geometry, and tighter toolbar wrappers. Layout migration version 8 updates exact previous defaults while preserving customized frames and pane widths.
- Verification: Full `swift test`, installed-app smoke, code-signature validation, and expanded, collapsed, and content-state visual comparisons passed. The normalized expanded dividers align at `x=416/816px` and the collapsed selected card aligns at `20,204–345,339px` at `2x`.
- Lesson: Compare window content to window content. Capture margins must be normalized before any pixel-derived layout constant is accepted.

### 195. Reference-aligned collapsed toolbar title

- Problem: After reference-margin normalization, the collapsed `All iCloud` title remained about `10px` left of Apple Notes at `2x`, making the gap from the sidebar button visibly too tight even though the rest of the collapsed layout was aligned.
- Fix: Changed only the collapsed title leading offset from `-16pt` to `-11.5pt`; expanded geometry remains unchanged. The `-11pt` and `-12pt` probes landed `2.2px` right and `1.7px` left of the reference, so the final constraint uses the Retina half-point between them.
- Verification: Vision OCR measured the pre-fix title origins at `x=309.7px` for Apple Notes and `x=300.0px` for Mudsnote; the final `-11.5pt` capture measures `x=309.9px`, a `0.2px` difference. The full Swift test suite, installed-app smoke, code-signature check, and toolbar-state regression passed.
- Lesson: Normalize the reference first, then remeasure each independent toolbar relationship; a global origin correction does not imply every local constraint should move by the same amount.

### 196. Reference-aligned expanded toolbar title

- Problem: The expanded top `All iCloud` title started `24.1px` left of Apple Notes at `2x`, even though the list's `Today` heading and pane divider already matched. Reusing a zero leading offset in the expanded state made the toolbar title visibly detach from the list's native header relationship.
- Fix: Added an independent `12pt` expanded title offset while retaining the measured `-11.5pt` collapsed offset. The visibility transition now restores the correct state-specific value instead of returning to zero.
- Verification: Normalized pre-fix OCR measured `x=455.0px` for Apple Notes and `x=430.9px` for Mudsnote; final expanded Mudsnote measures `x=454.9px`. The collapsed regression remains `x=309.9px` versus `x=309.7px`. The state-transition regression, full tests, installed smoke, packaging, and signature verification passed.
- Lesson: A toolbar item can occupy different AppKit tracks as neighboring items appear or disappear; expanded and collapsed title origins must be calibrated and restored independently.

### 197. Reference-aligned editor date baseline

- Problem: The centered editor date began `13.5px` below Apple Notes in both normalized empty and content captures, while the collapsed editor title was already within `2px` vertically. Moving the whole editor stack would have regressed the title and body.
- Fix: Reduced the editor top inset from `13pt` to `6.25pt` and increased date-to-title spacing from `4pt` to `10.75pt`. Their invariant `17pt` sum moves only the date row upward by `6.75pt` while preserving the title/body origin.
- Verification: Final empty and content OCR both measure the Mudsnote date at `y=123.0px`, exactly matching Apple Notes. The collapsed editor title remains `y=184px` versus `y=186px`. Full tests, installed smoke, packaging, and signature validation passed.
- Lesson: When one row in a vertical stack is misaligned but downstream content is correct, preserve the cumulative downstream offset and redistribute spacing before moving the entire stack.

### 198. Reference-aligned editor date center

- Problem: With the date baseline fixed, Apple Notes centered the date near `x=1311.9px` in both normalized empty and content references, while Mudsnote remained around `x=1328–1329px` because it centered over the entire editor pane.
- Fix: Added an independent `-8.5pt` horizontal center offset to the date label, matching the visible editor region without moving title/body content or changing pane geometry.
- Verification: Final empty-state OCR centers Apple Notes and Mudsnote at `x=1311.9px`; content-state Mudsnote centers at `x=1310.6px`, within `1.3px` of the `x=1311.9px` reference. The `y=123px` baseline and collapsed title remain unchanged. Full tests, installed smoke, packaging, and signature validation passed.
- Lesson: Perceived centering in a scrollable editor may use the unobstructed content region rather than the full pane bounds; calibrate the status row independently when the content origin is already correct.

### 199. Native toolbar interaction feedback

- Problem: The compact toolbar matched the Notes silhouette at rest, but borderless buttons inside static glass did not expose macOS hover or pressed feedback; replacing the group with a stock toolbar item group made every segment about `44pt` and visibly oversized.
- Fix: Kept the measured `155x32pt` native `NSGlassEffectView` group and five `31pt` tracks, changed its command buttons to AppKit `.toolbar` buttons with `showsBorderOnlyWhileMouseInside`, and changed New Note plus the collapsed sidebar control to native macOS 26 `.glass` buttons. Expanded Add Folder and Sidebar Toggle now use the same system hover-only toolbar treatment.
- Verification: Full tests, installed-app library smoke, packaging, and signature validation passed. The packaged content-state comparison is `/tmp/mudsnote-visual-qa-199-native-hover/apple-notes-vs-mudsnote.png`; real pointer captures `/tmp/mudsnote-native-button-hover.png` and `/tmp/mudsnote-native-button-rest.png` differ, proving the native hover state is rendered while the resting group remains compact.
- Lesson: AppKit's fully automatic toolbar group prioritizes standard hit targets over reference geometry. Composing public `NSGlassEffectView` and `NSButton` controls preserves native animation while allowing a reference-sized command group.

### 200. Reference-aligned compact glass buttons

- Problem: The editor command cluster began too close to the editor divider, and the compact `.glass` buttons rendered their SF Symbols at roughly half the Apple Notes reference size because AppKit reduced the standard symbol canvas inside the `30pt` bezel.
- Fix: Added a `44pt` layout slot that keeps the native New Note button `30pt` wide while moving its center to the reference offset, then gave compact glass controls a dedicated `12pt` SF Symbol configuration with unscaled native drawing. The expanded toolbar, search field, pane dividers, and expanded sidebar controls remain unchanged.
- Verification: Expanded and collapsed packaged-app comparisons are `/tmp/mudsnote-visual-qa-200-final-expanded/apple-notes-vs-mudsnote.png` and `/tmp/mudsnote-visual-qa-200-final-collapsed/apple-notes-vs-mudsnote.png`. Full tests, installed-app library smoke, packaging, and strict signature validation passed.
- Lesson: A system symbol's configured point size is not its final `NSImage.size`; compact native bezels need a symbol configuration based on the resulting image canvas, not the nominal point value alone.

### 201. Reference-aligned editor tool capsule

- Problem: The editor-tools capsule began about `7pt` left of the normalized Notes reference, its generic `19pt` SF Symbols crowded the five compact tracks, `Aa` was rendered into a bitmap, and AppKit drew an extra item-level outline around the shifted glass surface.
- Fix: Added a transparent `162pt` toolbar slot with the existing `155x32pt` native glass capsule trailing-aligned, introduced an editor-only `14pt` SF Symbol configuration, replaced the bitmap `Aa` with a native `13pt` regular text button, and disabled the outer `NSToolbarItem` border so only the glass material draws the capsule.
- Verification: The final packaged comparison is `/tmp/mudsnote-visual-qa-201-editor-tools-final/apple-notes-vs-mudsnote.png`; its toolbar crop shows reference-aligned capsule bounds and one outline. Full tests, installed-app library smoke, packaging, and strict signature validation passed.
- Lesson: Use a transparent layout slot to position a native material without changing its geometry, and explicitly suppress item chrome when the contained AppKit view already owns the visible surface.

### 202. Linear post-save snapshot update

- Problem: Every autosave removed the edited note from the up-to-`10,000`-entry library snapshot, appended its replacement, then sorted the entire array on the main thread. The first linear prototype still spent about `60ms` standardizing every URL in the removal loop.
- Fix: Added a pure ordered-snapshot upsert that removes matching raw paths, finds the modified-date insertion point with binary search, inserts once, and trims once. URL normalization now happens at the save boundary, with raw and normalized old/new paths supplied to the hot loop.
- Verification: Ordering, rename replacement, duplicate prevention, capacity, autosave, and date-group sorting tests pass. A debug-build `10,000`-entry update stays below the `50ms` regression gate across three consecutive runs. Full tests, packaging, installed-app smoke, strict signature verification, and collapsed-state visual QA passed.
- Lesson: Moving from sort to insertion is not enough when per-element normalization dominates; canonicalize identifiers at mutation boundaries and keep the array loop allocation-light.

### 203. Snapshot-backed rich Markdown serialization

- Problem: Autosave serialized the whole attributed document on the main thread, and every formatting run fetched and bridged the full Swift `String` to `NSString` again before extracting its substring. Dense formatting therefore repeated whole-document work thousands of times.
- Fix: Added one serialization-scoped context that snapshots the source `NSString` once and caches `NSFontManager` traits by font identity. Lines, tables, and inline runs share that context while preserving the existing synchronous save ordering and exact Markdown output.
- Verification: A 5,000-run alternating-format document improved from about `41ms` to stable `27ms` debug runs, remains below a `50ms` regression gate, and compares against the complete expected Markdown. Full tests, packaging, installed-app smoke, strict signature verification, and content-state visual QA passed.
- Lesson: Cache immutable document-wide values at the serialization boundary; repeated Swift/Foundation bridging inside a per-run loop can dominate more than the formatting logic itself.

### 204. Incremental folder-tree lifecycle projection

- Problem: Creating, renaming, or deleting a folder recursively rescanned the complete source directory tree on the main thread before repainting the sidebar. Large hierarchies could therefore stall a direct user command, and an older deferred scan could overwrite a newer local mutation.
- Fix: Added a bounded in-memory folder-tree projection for sorted insertion, subtree path remapping, and subtree removal. Lifecycle commands now update that snapshot immediately, while a generation guard rejects stale deferred scans and the filesystem monitor remains responsible for external changes.
- Verification: Snapshot-isolation tests prove local lifecycle changes do not synchronously absorb an unrelated external directory. A 10,000-row insertion test improved from about `126ms` total test time to stable `38–40ms` runs and passes a `<50ms` operation gate. Full tests, packaging, installed-app smoke, strict signature verification, and expanded visual QA passed.
- Lesson: A loaded navigation hierarchy should be mutated as application state; recursive filesystem discovery belongs to cancellable background validation, not the command path.

### 215. Registered macOS library folders

- Problem: The macOS source pane could create and delete subfolders but did not expose the existing multi-root storage model as a safe library workflow. Extra top-level roots were treated like ordinary folders, so deleting one could affect its contents, no folder context menu revealed its Finder location, and a recently opened external `.hermes/SOUL.md` file could become the automatic launch selection even though `.hermes` was not registered.
- Fix: Added `File > 将文件夹添加到资料库…` and the same action on the library group context menu. Registered top-level folders now expose `在 Finder 中显示` and `从资料库移除`; removal clears only Mudsnote registration and library UI metadata while preserving every file. Nested managed folders retain rename and destructive delete actions. Registration rejects duplicate and parent/child-overlapping roots and refreshes the source tree, note snapshot, tags, search session, and filesystem monitor. The launch shell, full All Notes snapshot, tags, and library search now use configured roots instead of expanding every recent external file's parent directory.
- Lesson: A registered source and a managed child folder have different ownership semantics. Removing a source must never be implemented by reusing filesystem deletion, and recent external documents must not leak across launches into the library's automatic selection.

### 216. Quiet native inline folder naming

- Problem: The temporary `新建文件夹` row drew a bright blue rounded rectangle around the entire text field. Inside the compact dark source list this looked like a separate form control, crowded the selected text, and broke the native sidebar rhythm.
- Fix: Kept the shared AppKit field editor and full-name selection behavior, but removed the custom background and accent border, retained a borderless no-focus-ring field, and reduced its layout height from `24pt` to the native single-line `20pt` alignment.
- Lesson: Field-editor behavior and custom field chrome are independent. Preserve AppKit input and IME semantics while letting the source row provide the visual container.

### 217. Real-folder single-library sidebar

- Problem: A single configured library still appeared twice as the synthetic `All iCloud` aggregate and a default root forcibly titled `Notes`. After registering `Mudsbuild`, the sidebar therefore implied that both rows were required folders and obscured which physical directory quick capture actually used.
- Fix: Source roots now keep their real filesystem names. When exactly one top-level library is configured, that root becomes the selected library scope and the redundant aggregate row is omitted; `All iCloud` returns only when multiple top-level roots need a combined view or an explicitly opened external document is being projected.
- Lesson: Aggregate navigation is useful only when there is something to aggregate. A single-folder library should expose one truthful source identity instead of a synthetic total plus a renamed duplicate.

### 218. Immediate source-selection color

- Problem: Clicking another source row updated AppKit's selection immediately, but the custom yellow title color still followed the previous logical scope until a synchronous dirty-note save completed. The visible selection therefore appeared to lag behind the click.
- Fix: Source-cell presentation now derives its selected state from the outline view's current selected row and refreshes before save/navigation work begins. The logical scope still changes only after the current note saves successfully, and a failed save restores the previous selection.
- Lesson: Interaction feedback should follow the control's immediate selection state, while model navigation can retain its transactional save boundary. Visual acknowledgement must not wait behind synchronous persistence.

### 219. Mouse-up source navigation

- Problem: Removing the save delay made the next source turn yellow on mouse-down, before the user released the click. The response was fast but felt like the row had already moved underneath a still-held pointer.
- Fix: Primary mouse selection is now visually and logically deferred between mouse-down and mouse-up. The previous source stays yellow while pressed; releasing commits the new row, updates yellow styling, saves if necessary, and navigates. Keyboard source navigation remains immediate.
- Lesson: Fast feedback still needs the correct gesture boundary. List selection by pointer should commit on release, while keyboard selection should not inherit mouse-specific deferral.

### 220. AppKit-owned mouse-up commit

- Problem: The first mouse-up implementation waited for an overridden `mouseUp`, but `NSOutlineView.mouseDown` owns the complete tracking loop and consumes the release event before returning. The deferral flag therefore stayed active and real pointer clicks stopped navigating even though the isolated state test passed.
- Fix: The source outline now finishes and commits deferred selection immediately after `super.mouseDown` returns, which is AppKit's actual click-release boundary. The regression also asserts that the deferral state is cleared after commit.
- Lesson: AppKit controls may track press, drag, and release synchronously inside `mouseDown`; interaction tests must exercise the framework's real event boundary instead of assuming a separate `mouseUp` override will run.

### 221. Atomic source highlight and text color

- Problem: AppKit moved the native row selection background on mouse-down while the custom yellow title correctly waited for release, briefly splitting one selected state across two rows.
- Fix: Source rows now draw their selection background from the same visual-selection predicate as title, symbol, and count colors. During a held click the old row retains all selected styling; on release the background and foreground styling move together to the committed row.
- Lesson: A custom list selection must have one presentation source of truth. Mixing AppKit's pending row background with model-backed foreground colors creates contradictory feedback even when navigation timing is correct.

### 222. Immediate pointer visuals with release navigation

- Problem: Iteration 221 incorrectly delayed the existing AppKit row highlight until release. The intended behavior was to preserve the original mouse-down highlight and make only the custom foreground colors catch up to it immediately.
- Fix: Restored native row-selection drawing and made title, symbol, and count colors follow the outline's selected row even while logical navigation is deferred. Mouse-down now moves the complete visual selection; mouse-up still performs save-backed source navigation.
- Lesson: Visual selection timing and navigation timing are separate contracts. AppKit can acknowledge a pressed row immediately while expensive or transactional content changes wait for the completed click.

### 223. Synchronous pressed-row foreground repaint

- Problem: The pressed row's foreground values changed during mouse-down, but AppKit's synchronous outline tracking prevented the normal deferred display pass until release, so the yellow text still appeared late on screen.
- Fix: Pointer-deferral selection changes now force the containing window to display its freshly configured title, symbol, and count colors before returning to AppKit's tracking loop. Navigation remains release-bound.
- Lesson: Mutating view properties inside a synchronous event-tracking loop is not proof that pixels changed; immediate press feedback may require an explicit display pass before the loop resumes.

### 224. Pre-tracking pressed-row color preview

- Problem: Even a forced display from the outline selection notification remained too late in the real AppKit event path: the native highlight appeared inside `super.mouseDown`, while the custom foreground did not become visible until that tracking call returned on release.
- Fix: Before entering `super.mouseDown`, the outline now resolves the selectable row under the pointer, publishes it as the temporary visual selection, refreshes the title/symbol/count colors, and completes a display pass. AppKit then applies its original highlight behavior; release clears the preview and commits navigation. Disclosure-button presses do not create a row-color preview.
- Lesson: When a framework owns a blocking interaction loop, truly immediate custom feedback must be prepared before entering that loop rather than reacting to notifications emitted from within it.

### 225. Platform-scoped installed-artifact ownership

- Problem: An iOS-only worktree ran the macOS packaging script after its shared tests, replacing `/Applications/Mudsnote.app` with that branch's older macOS sources and making completed mac work appear to regress.
- Fix: Project instructions now prohibit macOS packaging from iOS-only tasks. `package_app.sh` also detects branches whose changes are confined to iOS and documentation, refusing to overwrite the shared installed app unless an explicit exception is supplied.
- Lesson: Git worktrees isolate source and build directories, not global deployment destinations. Parallel platform work needs ownership checks around `/Applications`, devices, servers, and every other shared live artifact.

### 226. Independent macOS and iOS delivery lanes

- Problem: A single `verify pr|full|live` entrypoint mixed macOS SwiftPM tests, iOS metadata checks, and macOS installation. Even after guarding `/Applications`, task intent and verification ownership remained ambiguous.
- Fix: Verification now has explicit `macos`, `ios`, and `both` scopes with independent PR, full, and live implementations. Devflow's one-argument PR/full calls safely detect the changed platform; live verification never infers an installation target. iOS live installs only to the connected phone, macOS live installs only to `/Applications`, and dual live requires an explicit `both` command.
- Lesson: Platform separation must cover validation and deployment entrypoints, not only source directories. Compatibility automation may infer read-only checks, but every live target must be named explicitly.

### 227. Scroll-safe source-list hover

- Problem: Source folder and tag rows each retained their own hover state. Scrolling beneath a stationary pointer could skip tracking-area exit events and leave several gray hover highlights painted at once.
- Fix: The source outline now owns one weak hovered row and reconciles it from the current pointer and visible rectangle whenever its clip view scrolls, matching the established note-list fix.
- Lesson: Hover in a reusable scrolling list is collection state, not independent row state; the container must clear the previous owner and recompute it after scrolling.

### 228. Title Return continues into the note body

- Problem: Pressing Return while editing a macOS library note title fell through to `NSTextField`'s default end-editing behavior, which left the title selected instead of continuing to the body.
- Fix: The title-field delegate now consumes Return after native IME handling, focuses the rich Markdown body, and places the insertion point at its first line without changing either field. Added direct AppKit regression coverage and an installed-app keyboard assertion to the library smoke.
- Lesson: A visually continuous title/body editor built from separate native controls needs an explicit Return transition; relying on single-line field-editor defaults breaks the expected Notes-style writing flow.

### 229. Main-editor commands and Inbox-first floating windows

- Problem: Slash commands could miss real keyboard input in the main editor, the selection toolbar was detached from the pointer and hid highlighting behind a second-level menu, and the floating-window manager could not create a fresh window or choose the expected Inbox destination.
- Fix: Main-editor slash suggestions now refresh after the text view finishes inserting text. The selection panel centers on the pointer, exposes highlight directly, and uses `Aa` for format conversion. Floating-window management adds a dedicated new-window action, with new floating notes preferring an existing `Inbox` or numbered Inbox folder and falling back to the default library's `Inbox`.
- Lesson: Editor affordances must be driven by post-input state, and creation commands should resolve their storage destination through one explicit policy shared by every entry point.

### 230. Pointer-centered selection toolbar without vertical drift

- Problem: Centering the selection toolbar on the pointer changed both axes, moving it away from its established position beneath the selected text.
- Fix: The toolbar now follows only the pointer's horizontal center while retaining the original selection-based vertical origin below the text.
- Lesson: Pointer-centered placement can be axis-specific; preserve the stable axis when only click reachability on the other axis needs improvement.

### 231. Customizable editor menus

- Problem: The editor's right-click menu and selection floating toolbar always showed a fixed command set, even when a writing workflow used only a small subset.
- Fix: The macOS Editor settings pane now independently selects visible right-click commands and selection-toolbar buttons. Existing commands remain enabled by default, choices persist, and library and floating editors read the saved configuration when constructing each menu.
- Lesson: Customization should filter one canonical command model at presentation time so behavior, shortcuts, and undo remain unchanged.

### 232. Compact floating-window management

- Problem: The floating-window manager was wider and taller than the floating note itself, and each open window used a loose two-line layout that made a short list feel oversized.
- Fix: The macOS manager now fits the 300-point floating-note width, uses a dense 36-point single-line row for each window, and tightens its title, search field, padding, icons, and corner radii. Rows fill the available width, while the vertical scroller appears only when more than five results require it.
- Lesson: A transient manager should inherit the scale of its owning window; compact one-line rows preserve scanability without turning a lightweight control into a second full-size surface.

### 233. Contained and motionless short floating-window lists

- Problem: The compact floating-window manager could still sit partly outside a resized note window, its red current-window dot repeated context the panel already implied, and a one-row list reacted to scrolling even though it had nowhere to go.
- Fix: The macOS manager now clamps its complete frame to the parent note window, removes the redundant current-window marker and selection plumbing, and enables both the vertical scroller and elastic scrolling only when the result count exceeds five rows. Returning to a short list also resets the scroll position.
- Lesson: A child panel should be constrained by its owning surface rather than only the screen, and a list without overflow should have neither a visible scrollbar nor invisible bounce behavior.

## Maintenance Rule

For every future Mudsnote fix:

1. Add a new numbered iteration.
2. Record the visible problem, the concrete fix, and the lesson.
3. If the issue remains partially unresolved, add it to the open-issue section instead of hiding it.
