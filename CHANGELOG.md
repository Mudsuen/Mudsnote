# Changelog

All notable changes to Mudsnote are documented in this file.

## [1.1.0] - 2026-12-03

### Added
- Wired normalized SQLite FTS5 trigram candidate prefilter (schema v4/v13) into macOS and iOS search engines with exact fallback and CJK recall.
- Adopted single-source `VERSION` file and git-commit-derived `CFBundleVersion` in `scripts/package_app.sh`.

### Changed
- Aligned macOS and iOS light/dark palettes onto MudsUI v0.3.0 APCA surfaces, capped wide-screen macOS editor measure to ~760pt, and eliminated `.buttonStyle(.plain)` and pressed-state alpha dimming.

### Fixed
- Isolated iOS `LibraryHomeView` scroll state to avoid full-body re-evaluation per frame.
- Replaced unbounded `OverviewMetrics.sizeCache` with bounded `NSCache`, added `deinit` observer cleanup, and removed `contentTintColor` mutation inside `draw(_:)`.
