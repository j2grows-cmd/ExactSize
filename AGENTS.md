# Agent guide

Instructions for any coding agent (Claude Code, Codex, Cursor, Copilot and others) and for people. `CLAUDE.md` points here; keep this file the single source of truth.

## Commands

- Platform-independent core (Linux or macOS): `cd Packages/J2Core && swift test`
  (Docker: `docker run --rm -v "$PWD":/w -w /w/Packages/J2Core swift:6.0-noble swift test`)
- iOS (macOS with Xcode 16 or later):
  `xcodebuild test -project ExactSize.xcodeproj -scheme ExactSize -destination 'platform=iOS Simulator,name=iPhone 16 Pro' CODE_SIGNING_ALLOWED=NO`

## Layout

- `Packages/J2Core`: pure Swift (Foundation only). Policy and data logic go here, with tests: entitlements, backup format, CSV, recurrence and reminders, chart data, report layout, parsing, search. No UIKit, SwiftUI, SwiftData or StoreKit.
- `ExactSize/`: SwiftUI app. Product identifiers live only in `App/AppConfiguration.swift`, the project build settings, `Configuration/`, `StoreKit/` and `codemagic.yaml`.
- The project uses Xcode 16 synchronized folders: new files in `ExactSize/`, `ExactSizeTests/` and `ExactSizeUITests/` are picked up automatically. Don't add file references to `project.pbxproj`.

## Rules

- **Backup and restore stay free** for any app that stores user-created data (`FeatureGate.canCreateBackup()` / `canRestoreBackup()` always return true).
- **Gating never hides data.** After a refund, an expired subscription or on a new device, existing data stays viewable, editable, deletable and in backups.
- **No new dependencies** and no backend, analytics or tracking without an explicit decision. If one is added, update the privacy manifest and policy.
- **No permission prompts at launch.** Ask in context. Don't add Info.plist usage descriptions unless a feature really needs one.
- UI-test launch arguments (`-J2UITesting`, `-J2SeedDemoData`, `-J2ForcePro`, …) are compiled out of Release builds. Keep it that way.
- The accessibility audit is a required CI gate. Don't silence findings; add an `AuditPolicy` exemption only with measured evidence (`docs/ACCESSIBILITY.md`).
- Never disable, skip or weaken a test to get CI green.
- Don't merge to `main` without review. Don't tag a release until the full iOS pipeline has passed.

## Reporting

Report results honestly and say how each was verified: **CI (macOS simulator)**, **Linux tests**, **static checks only**, or **needs a physical device**. Syntax parsing or static checks are not a successful iOS build.
