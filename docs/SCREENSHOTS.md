# Screenshot preparation

Required sets: **iPhone 6.9"** (1320 × 2868, iPhone 16/17 Pro Max) and **iPad 13"** (2064 × 2752, iPad Pro M4).
Apple scales these down for smaller devices.

## Capture

Automated: run the Codemagic workflow **ExactSize - App Store assets** (or GitHub Actions → **App Store assets**).
It builds the app, captures every screen below on iPhone and iPad simulators with deterministic demo photos,
composites the final artwork, validates it and packages `ExactSize-AppStore-Assets.zip`. Details in
[`scripts/marketing/README.md`](../scripts/marketing/README.md). The finished files are in `marketing/app-store/en-GB/`.

## Shot list

| # | Screen | Set-up | Headline | Supporting text |
|---|---|---|---|---|
| 1 | Results (After) | Generated 4.8 MB photo fitted to 200 KB (the real result is shown) | **Perfect Size. Every Time.** | Your precision image toolkit. |
| 2 | Configure, Size | Same photo, 200 KB limit selected | **Compress to Your Target Size** | Choose your desired KB or MB. |
| 3 | Configure, Exact | Passport / ID preset (600 × 600), Crop to fill | **Resize with Precision** | Take control of image dimensions. |
| 4 | Configure, Format | Scrolled to the Format card, JPEG / PNG / HEIC visible | **Convert Image Formats** | Save in the format you need. |
| 5 | Import | Empty state, privacy note visible | **Your Photos Stay Private** | On-device image processing. |
| 6 | Results list | Batch of 6 fitted to 500 KB | **Pay Once. Yours Forever.** | No subscriptions or adverts. |

iPad uses the side-by-side Configure and Results layouts (preview left, settings right). The header and search
artwork reuse captures 1, 2, 3 and 5.

## Style

Brand indigo gradient (from the app icon) with a soft centre glow, the icon's viewfinder corners around the device,
headline in white SF Pro Bold and supporting text in lavender SF Pro Medium at about half the headline size. The key
control of each screen is magnified in place. Keep headlines under 30 characters and
supporting text under 35. No prices or price comparisons in screenshots ("Pay once" describes the business model and
is fine; "£2.99" or "cheaper than…" is not).
