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

| # | Screen | Set-up | Headline | Supporting text |
|---|---|---|---|---|
| 1 | Results (After) | A real portrait photo processed to 200 KB (e.g. 4.8 MB → 196 KB) | **Perfect Size. Every Time.** | Your precision image toolkit. |
| 2 | Configure, Size | Same photo, 200 KB limit selected | **Compress to Your Target Size** | Choose your desired KB or MB. |
| 3 | Configure, Exact | Passport / ID preset (600 × 600), Crop to fill | **Resize with Precision** | Take control of image dimensions. |
| 4 | Configure, Format | Scrolled to the Format card, JPEG / PNG / HEIC visible | **Convert Image Formats** | Save in the format you need. |
| 5 | Import | Empty state, privacy note visible | **Your Photos Stay Private** | On-device image processing. |
| 6 | Results list | Batch of 6 | **Pay Once. Yours Forever.** | No subscriptions or adverts. |

iPad: use the side-by-side Configure and Results layouts (preview left, settings right).

## Style

Indigo (#4F46E5) caption band at the top: headline in white SF Pro Display Bold, supporting text below it in white
SF Pro Text Regular at about 60% of the headline size. Device frame optional. Keep headlines under 30 characters and
supporting text under 35. No prices or price comparisons in screenshots ("Pay once" describes the business model and
is fine; "£2.99" or "cheaper than…" is not).
