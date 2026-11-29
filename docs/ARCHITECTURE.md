# Architecture

```
ExactSize (SwiftUI app target, iOS/iPadOS 17+)
 ├─ App/            AppConfiguration, @main + AppEnvironment + ErrorCenter, Workspace (session state),
 │                  SampleImages (DEBUG-only UI-test fixtures)
 ├─ Engine/         Pure ImageIO / Core Graphics processing — no UIKit or SwiftUI
 │   ├─ OutputFormat        JPEG / PNG / HEIC, run-time HEIC encoder check, transparency rules
 │   ├─ ProcessingSettings  SizeTarget presets, ResizeMode, ResizeGeometry (pure layout maths), ByteCountText
 │   ├─ ImageProcessor      inspect → decode at needed size → lay out → measured compression → write
 │   ├─ BatchProcessor      sequential batch, per-item results, cancellation; WorkingFiles (temp area)
 │   └─ ZipArchive          store-only ZIP writer + CRC-32
 ├─ Services/       Photos picker transfer, add-only Photos saver, Files exporter, thumbnail cache, launch args
 ├─ DesignSystem/   Theme (generated indigo palette), components (step indicator, chips, previews)
 └─ Features/       ImportView (RootView.swift), ConfigureView, ResultsView, Settings, Onboarding
Packages/J2Core     Template core package (number parsing is used for custom sizes), tested on Linux
```

## Target-size algorithm

1. **Plan** output dimensions from the resize mode (`ResizeGeometry`, orientation-corrected source size).
2. **Decode once** with `CGImageSourceCreateThumbnailAtIndex` at the longest side actually needed, with the EXIF
   transform applied. A 48 MP photo reduced to 1,600 px is never fully decoded (verified by `MemoryTests`).
3. **Lay out** onto the exact canvas (fit, or centred crop). Transparent sources are flattened onto white for JPEG/HEIC.
4. **Compress, measuring every candidate** (the actual `CGImageDestination` output bytes):
   - JPEG/HEIC: try quality 0.95; if too big, binary-search quality in [0.40, 0.95] (6 steps).
   - If even 0.40 is too big, shrink by `sqrt(target / measured) × 0.92` (clamped 25–90% per step), always
     re-scaling from the full-quality base so softening never accumulates, and search again.
   - At 32 px a last-resort quality of 0.10 is tried; otherwise the run fails with `targetUnreachable`, quoting the
     smallest size achieved. Nothing is written for a failure.
   - PNG is lossless, so only dimensions are reduced.
5. **Never worse than the original:** an original that already meets every setting (same format and size, within the
   limit, metadata kept) is copied byte for byte; a same-size lossy re-encode is capped at the original's size.
6. Every compromise (reduced dimensions, low quality, flattened transparency, upscaling prevented) is returned as a
   plain-language note and shown on the result.

## Files and privacy

- Imports are copied into `tmp/ExactSize/Imports`; outputs go to `tmp/ExactSize/Outputs/<run>`; ZIPs to `tmp/Exports`.
  All are deleted at launch, on Start over, and when a new run replaces old results. Originals are only ever read.
- Photos import uses `PhotosPicker` (out of process, no permission, `.current` encoding to keep HEIC originals).
- Save to Photos adds the encoded file as the asset resource (no re-encode) with add-only permission.
- No network, analytics, accounts or storage of user content. Only the last-used settings are kept (UserDefaults).

## Concurrency and memory

`Workspace` is `@MainActor`; the batch runs in a nonisolated async function, one image at a time inside an
`autoreleasepool`, so peak memory is one image regardless of batch size. Cancellation is checked between images
and between encodes; a cancelled image leaves no file and finished outputs are kept.

## Accessibility

See `ACCESSIBILITY.md`. The audit runs on Import, Configure, Results, Settings and Onboarding in light, dark and
AX-XL text sizes as a required CI gate.
