# Photo workflow on macOS 15

The work starts from `codex/macos-15` at `418ae69`, on an Apple M3 running macOS 15.7.3 with Swift 6.2.4.

## Changes

The Develop zoom controls keep their intrinsic size instead of stretching their capsule.

The import grid has a Select All checkbox for the source shown. Its mixed state indicates that only some eligible photos are chosen. Photos already imported remain excluded.

The import destination panel offers deletion of imported photos from memory cards. This option is off in each new window and requires confirmation. It acts only after a completed, verified import, never on a folder source or a cancelled import. Each original is checked for its location, volume, size and modification date, then compared by SHA-256 with every destination and backup before deletion. Unselected photos, files excluded by Raw Only, and other card contents remain. A cleanup error leaves the remaining originals and prevents automatic ejection.

Export offers Put in Subfolder and a folder name. The folder is created when a file is exported. Export presets remember this choice. Invalid names cannot select a parent folder or an absolute path.

The installed app is to be named `Redlamp.app`, not `Redlamp Sequoia.app`. Its bundle name and display name already say Redlamp.

## macOS 15 compatibility

Move to Trash and Command-Delete already existed. They were unavailable because the library could not open: the macOS 15 SQLite trigram tokenizer rejects `remove_diacritics 1` during schema migration 7. A capability probe selects plain trigram on this SQLite. The index writer already folds accents and width before indexing, so search keeps those comparisons.

Existing UI test expressions needed explicit numeric types or a separate intermediate value to compile under Swift 6.2. These changes do not alter the assertions and are committed as `29e4bc6`.

## Verification

The configured build Mac does not resolve on this installation, and mise is not installed. Verification uses Xcode through `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, and the verified SwiftFormat in `build/local-tools`.

The first targeted run reached 28 tests. Only two new assertions failed because the fixture returns paths relative to DCIM, including `100CANON/`, rather than bare filenames. Those expectations have been corrected.

The app build passed. Its log is `build/app-changes-build.log`.

The full Document suite ran 266 tests and reported 26 issues, all involving AVIF encoding, which this macOS ImageIO cannot provide. The new subfolder tests and ExportSettingsTests passed. The log is `build/document-changes-full.log`.

The full UI suite ran 1,502 tests and reported 51 issues. ImportWindowTests, including all new selection and card cleanup tests, and MoveToTrashTests passed. Other failures concern locale-dependent number formatting, MLX acknowledgements left at the old version by the previous adaptation, Apple Photos and window layout, image comparisons, and performance assumptions. The log is `build/ui-changes-full.log`.

The full Library suite could not compile its existing benchmark duration expressions. Attempts to get past them exposed further existing expression type-checking failures in fixture, query and moment tests. Those exploratory test edits were removed to keep this task scoped. The logs are `build/library-changes-full.log`, `build/library-changes-targeted.log` and `build/library-changes-full-final.log`. Library startup and schema creation are exercised successfully by MoveToTrashTests.

The smoke run finished with eight passes, five skips and two failures. The failures and skips concern synthetic Latin keyboard events that the active Ukrainian layout cannot generate. Photo opening, export, panel sliders and menu actions passed. The report is `build/e2e/photo-workflow-smoke/report.md`.

The first focused run could not activate the export checkbox in the background or reach the card cleanup checkbox without scrolling. The regression driver now scrolls to the card checkbox, waits for its confirmation, and marks the interactive checks as requiring focus. A foreground retry stopped because Safari held focus. The reports are `build/e2e/photo-workflow-focused/report.md` and `build/e2e/photo-workflow-focused-final/report.md`. No system input source was changed.

The failure captures show the compact zoom controls with Fit, Fill, 1:1, 2:1 and the percentage visible, instead of the oversized capsule.

The final targeted run passed all 29 tests in ImportWindowTests, MoveToTrashTests and ExportSheetTests, including that card deletion stays off until its warning is confirmed. Its log is `build/ui-changes-targeted-final.log`. SwiftFormat, the focus-ring check and `git diff --check` passed.

The final app build and signature verification passed. The app is installed and running at `/Users/andriybinio/Applications/Redlamp.app`. The previous bundle is kept in `build/Redlamp-before-photo-workflow.app`. The installed app starts without library errors, and its index is at schema 17.

A separate screenshot launch did not fully isolate preferences despite setting `CFFIXED_USER_HOME`: it selected the existing smoke-input folder. The previously used folder, `07`, was restored before installing and opening the app. No photo edits were changed.

The added regression coverage extends `import.from-folder` and `import.card-moments`, and adds `export.subfolder`. Existing trash scenarios exercise the context menu and delete keys.
