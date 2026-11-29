# ExactSize

Resize and compress photos to meet upload limits — a maximum file size, exact pixel dimensions, or both — on iPhone
and iPad. Paid download (£2.99), fully offline, no accounts, ads, subscriptions or backend.

**Import → Configure → Export**

- Import one or many photos from Photos (system picker, no permission) or Files; see dimensions, format and size.
- Size limits: 50 KB, 100 KB, 200 KB, 500 KB, 1 MB, 2 MB, 5 MB or custom — measured on the real encoded file.
- Resize: exact width × height with aspect lock, percentage, Fit or Crop, common presets, optional no-upscaling.
- Formats: JPEG, PNG, HEIC (when the device can encode it); transparency guidance; optional metadata removal.
- Batch with progress, per-photo results, cancellation; before/after preview, size saved, Save to Photos/Files,
  share sheet and ZIP.

Built from **J2 iOS Template 0.1.0** (`.j2template.json`), keeping its GitHub Actions CI (Linux core tests, iOS 26 and
18 simulators, unit + UI tests, mandatory accessibility audit) and Codemagic TestFlight workflow.

| Doc | |
|---|---|
| [ARCHITECTURE](docs/ARCHITECTURE.md) | Engine, algorithm, files, concurrency |
| [PRIVACY_POLICY](docs/PRIVACY_POLICY.md) | Draft policy and App Privacy answers |
| [APP_STORE_LISTING](docs/APP_STORE_LISTING.md) | Metadata draft |
| [SCREENSHOTS](docs/SCREENSHOTS.md) | Screenshot preparation |
| [CODEMAGIC](docs/CODEMAGIC.md) | TestFlight setup |
| [RELEASE_CHECKLIST](docs/RELEASE_CHECKLIST.md) | Before every release |
| [RELEASE_READINESS](docs/RELEASE_READINESS.md) | Test evidence and open risks |

## Checks

```bash
cd Packages/J2Core && swift test
xcodebuild test -project ExactSize.xcodeproj -scheme ExactSize -destination 'platform=iOS Simulator,name=iPhone 16 Pro' CODE_SIGNING_ALLOWED=NO
```

CI runs on pull requests, pushes to `main` and manual dispatch (Actions → CI → Run workflow).
