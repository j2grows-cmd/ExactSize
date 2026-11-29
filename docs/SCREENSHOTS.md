# Screenshot preparation

Required sets: **iPhone 6.9"** (1320 × 2868, iPhone 16/17 Pro Max) and **iPad 13"** (2064 × 2752, iPad Pro M4).
Apple scales these down for smaller devices.

## Capture

1. Simulator: iPhone 17 Pro Max (or 16 Pro Max) and iPad Pro 13-inch (M4), light appearance, 9:41 status bar:
   `xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4`
2. Run the app from Xcode with launch arguments `-J2UITesting -J2SkipOnboarding -J2SeedDemoData` (DEBUG only) to load
   three deterministic sample photos, or use your own photos for more appealing shots (recommended for 1, 2 and 4).
3. `testCaptureScreenshots` in `ExactSizeUITests` also saves Configure and Results screenshots into the test result
   bundle (`UITests.xcresult` artifact in CI) for a quick check.
4. Capture with `xcrun simctl io booted screenshot 01-import.png`.

## Shot list

| # | Screen | Set-up | Caption |
|---|---|---|---|
| 1 | Configure | A real portrait photo, 200 KB selected | **Make any photo fit** — choose a size limit |
| 2 | Results (After) | Same photo processed | **Exact, not estimated** — 4.8 MB → 196 KB |
| 3 | Configure, Exact | Passport / ID preset, Crop to fill | **Exact pixels** — passport, profile, HD |
| 4 | Results list | Batch of 6 | **Whole batches at once** — save or share as ZIP |
| 5 | Import | Empty state | **Private and offline** — originals never touched |
| 6 | Dark mode Configure | Any | **Looks great in dark mode** |

iPad: use the side-by-side Configure and Results layouts (preview left, settings right).

## Style

Indigo (#4F46E5) caption band at the top, white SF Pro Display Bold captions, device frame optional. Keep captions
under 30 characters. No pricing claims in screenshots.
