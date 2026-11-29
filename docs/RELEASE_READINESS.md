# ExactSize 1.0 — release readiness

_29 November 2026. Branch `claude/brave-lovelace-jyx9fq`. Evidence is from GitHub Actions macOS runners
(Xcode latest stable, iPhone 16 Pro simulators on iOS 26 and iOS 18.6) unless stated._

## Verdict

**Ready for TestFlight once three owner actions are done** (create the App Store Connect record, set
`APP_STORE_APPLE_ID`, publish the privacy policy and support pages). **Not yet ready for App Store submission**:
it still needs a physical-device pass (see "Not verified").

## Test evidence (CI, macOS simulator)

| Suite | iOS 18.6 | iOS 26 |
|---|---|---|
| Build for testing | ✅ | ✅ |
| Unit tests (52; 1 skipped by design*) | ✅ 52/52 | ✅ 52/52 |
| UI tests (9) | ✅ 9/9 | ✅ 9/9 |
| Accessibility audit (15 screen × appearance cases) | n/a (runs on latest iOS only) | see `CI_STATUS` below |
| J2Core package (Linux + macOS) | ✅ | ✅ |

\* `testUnsupportedFormatFailsClearly` only runs on a runtime without a HEIC encoder; both runtimes have one.

### Measured results (from CI logs)

Target sizes, 12 MP worst-case noise image (PNG source → JPEG). Every file is measured on disk:

| Limit | Actual bytes | Dimensions | Quality |
|---|---|---|---|
| 50 KB | 49,878 | 1000 × 750 | 0.46 |
| 100 KB | 98,086 | 1000 × 750 | 0.64 |
| 200 KB | 199,387 | 1332 × 999 | 0.66 |
| 500 KB | 492,413 | 2106 × 1579 | 0.59 |
| 1 MB | 999,258 | 2978 × 2233 | 0.53 |
| 2 MB | 1,941,422 | 4000 × 3000 | 0.46 |
| 5 MB | 4,949,777 | 4000 × 3000 | 0.78 |

Real photographs compress far better than random noise, so they keep more pixels at a given limit.

- **Memory:** 48 MP JPEG → 1600 px with a 500 KB limit: peak footprint growth **24.8 MB** (a full RGBA decode
  would be 192 MB).
- **Formats read:** JPEG, PNG, HEIC, TIFF, GIF, BMP. **Formats written:** JPEG, PNG, HEIC.
- **Very small / impossible targets:** 5 KB succeeds (reduced dimensions, measured ≤ 5,000 B); 300 B fails with
  an explicit `targetUnreachable` message quoting the smallest achievable size, and writes no file.
- **Very large target:** 100 MB keeps 4000 × 3000 at quality 0.95 with no compromise notes.
- **Orientation:** EXIF-6 photo (stored 400 × 200) outputs 200 × 400 with pixels rotated (red half on top),
  orientation tag reset to 1, with and without metadata; also correct after percentage and fit resizing.
- **Aspect ratio:** 500 random source/box pairs within ±1 px; on-disk fit (1000 × 750) and crop (600 × 600).
- **Transparency:** PNG keeps alpha; JPEG and HEIC fill transparent areas with white and add a note.
- **Metadata:** removal drops GPS, DateTimeOriginal and LensModel; keeping preserves GPS and lens.
- **Originals:** byte-for-byte and modification date unchanged after four processing modes; an original that already
  fits is copied byte for byte.
- **Batch:** shared settings across 3 images; a corrupted file fails alone while the other 3 succeed, with progress
  reported for every item; cancelling after 2 of 6 keeps the 2 outputs and marks 4 cancelled with no partial files;
  cancelling mid-image produces no failure and no stray file.
- **Temporary files:** new run deletes previous outputs; Start over deletes all working copies and ZIPs; sources untouched.
- **ZIP:** structure, CRC-32 (check value `CBF43926`), names (duplicates de-duplicated) and data verified by parsing.

## Defects found and fixed during verification

| # | Found by | Defect | Fix |
|---|---|---|---|
| 1 | CI build | ZIP DOS date expression exceeded the type checker's time limit | Split into typed sub-expressions |
| 2 | Review | "Used enough of the limit" assertion wrong when max quality already fits | Assert only when quality was constrained |
| 3 | UI tests | Assertion expected unformatted number; VoiceOver label is localised ("2,268") | Normalise digits in test |
| 4 | UI tests (iOS 26) | App launch timed out: sample photos generated synchronously at launch | Generate off the main thread |
| 5 | Audit | Step indicator used fixed-size circles/labels (Dynamic Type) | Scalable text + decorative segments |
| 6 | Audit | Size chips in `LazyVGrid` reported partial Dynamic Type support | Non-lazy rows, 2 columns at AX sizes |
| 7 | Audit | Bordered buttons measured 2.3–4.4:1 text contrast | Opaque outlined style (≥ 5.5:1) |
| 8 | Audit | Thumbnails labelled with raw file names | "Photo N of M" + readable name value |
| 9 | Audit | Content under pinned action bars; bars too tall at AX sizes | Actions inline at AX sizes; narrow, logged exemption for content covered by the bar (never the bar's controls) |
| 10 | Audit | Onboarding text clipped | Shorter copy, wrapping text |
| 11 | Audit | Import actions pushed off-screen at AX-XL; long support link truncated | Compact hero at AX sizes; "Email support" |

## Not verified (needs a person or a device)

- Physical iPhone and iPad: Photos picker with real HEIC, Live Photos, ProRAW, panoramas, iCloud-only originals;
  Files import from iCloud Drive; Save to Photos permission (allow / deny); Files export; share sheet; ZIP to Mail.
- Real-device memory under 50-photo batches and 48 MP originals (simulator footprint measured only).
- iPad multitasking (Split View / Stage Manager) layouts; landscape on iPad. CI runs on iPhone simulators only.
- VoiceOver walkthrough, Dynamic Type AX5, Reduce Motion, Increase Contrast by hand.
- Codemagic signed build and TestFlight upload (needs the App Store Connect app record and Apple ID; not run).
- Acceptance by real size-limited upload forms.

## Remaining risks

1. **Placeholder URLs/email**: `https://j2grows.co.uk/exactsize`, `/privacy` and `support@j2grows.co.uk` are
   assumptions; confirm or change in `AppConfiguration.swift`, docs and App Store Connect before submission.
2. **Quality vs dimensions trade-off** is tuned on synthetic noise. The 0.40 quality floor and 25%-per-step shrink
   are sensible defaults but should be eyeballed on real portraits at 50–100 KB.
3. **HEIC output** is accepted by few upload forms; the UI says so. HEIC is flattened (no alpha) by design.
4. **"KB" means 1,000 bytes.** A site that means 1,024 bytes is still satisfied (stricter); stated in code.
5. **Very large non-JPEG sources** (e.g. 100 MP PNG/TIFF) can't use JPEG's reduced-size decoding, so peak memory is
   higher than the 24.8 MB measured for JPEG. Sequential processing bounds it to one image at a time.
6. **Accessibility audit heuristic on iOS 26** flagged Dynamic Type on scrolling content inconsistently in the sibling
   AquaJournal app; ExactSize fixed every attributable finding rather than adding exemptions.

## Owner actions before TestFlight

1. Register `uk.co.j2grows.exactsize`, create the App Store Connect app (£2.99, Photo & Video).
2. Put the app's Apple ID into `codemagic.yaml` (`APP_STORE_APPLE_ID`) and start **ios-testflight** in Codemagic.
3. Publish `docs/PRIVACY_POLICY.md` at the privacy URL and a support page; confirm the support email.
4. Capture screenshots per `docs/SCREENSHOTS.md`; fill metadata from `docs/APP_STORE_LISTING.md`.
5. Merge to `main` after review (the repository's default branch is currently this feature branch, because the
   repository was empty; consider creating `main` from it and making that the default).
