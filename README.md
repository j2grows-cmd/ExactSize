# ExactSize

Generated from the J2 iOS Template 0.1.0. The configuration used is recorded in `.j2template.json`.

| | |
|---|---|
| Bundle identifier | `uk.co.j2grows.exactsize` |
| Minimum iOS | 17.0 |
| Monetisation | free |
| Modules on | onboarding |
| Modules off | cloudkit, storekit, photos, notifications, backup, pdf, csv, charts |

## Products

| Product ID | Kind |
|---|---|
| — | free app |

## Build and test

```bash
cd Packages/J2Core && swift test
```

```bash
xcodebuild test -project ExactSize.xcodeproj -scheme ExactSize -destination 'platform=iOS Simulator,name=iPhone 16 Pro' CODE_SIGNING_ALLOWED=NO
```

Before release, work through `docs/RELEASE_CHECKLIST.md` and fill in `docs/PRODUCTION_READINESS_TEMPLATE.md` with evidence.
Template upgrades: see the template's `docs/template/VERSIONING.md`.
