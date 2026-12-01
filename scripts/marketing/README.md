# App Store marketing assets

`generate-app-store-assets.sh` produces every App Store image from the real app, with no manual capture or editing:

1. Builds ExactSize (Debug, simulator, unsigned).
2. Creates and boots an iPhone 6.9-inch (17 Pro Max, or the newest Pro Max available) and an iPad 13-inch
   (iPad Pro M5/M4) simulator: light appearance, 9:41 status bar, full battery, en-GB.
3. Runs `ExactSizeUITests/MarketingCaptureTests`, which launches the app with `-J2SeedMarketing hero|batch`.
   That loads generated landscape photos (`ExactSize/App/MarketingSamples.swift`, DEBUG only, compiled out of
   Release). The hero photo's JPEG is tuned to show as **4.8 MB**, so screenshot 1 shows a real 4.8 MB → ~200 KB run.
4. Captures the six screens at native resolution, with the frames of the elements to magnify and the real values
   the artwork quotes (before and after file sizes).
5. `compose.py` (Pillow) composites the screenshots, header and search artwork and a contact sheet.
6. `validate.py` checks sizes, PNG format, no alpha, sRGB profile, Apple safe areas, text and device placement,
   the quoted sizes and the ZIP contents. Any problem fails the run.
7. Packages `marketing/app-store/en-GB/ExactSize-AppStore-Assets.zip`.

## Running it

- **Codemagic:** start the **ExactSize - App Store assets** workflow (`app-store-assets` in `codemagic.yaml`).
  Download `ExactSize-AppStore-Assets.zip` and `contact-sheet.png` from the build's Artifacts.
- **GitHub Actions:** Actions → **App Store assets** → Run workflow (it also runs when this pipeline changes).
  The artifact is `ExactSize-AppStore-Assets`.
- **A Mac:** `scripts/marketing/generate-app-store-assets.sh` (Xcode 16 or later, python3).

## Output

| Folder | Size (px) | Use in App Store Connect |
|---|---|---|
| `screenshots/iphone/6.9-inch/` | 1320 × 2868 | iPhone, large display (6.9") |
| `screenshots/iphone/6.3-inch/` | 1206 × 2622 | iPhone, medium display (6.3") |
| `screenshots/ipad/13-inch/` | 2064 × 2752 | iPad 13" |
| `header/` | 3840 × 1646 and 5244 × 2950 | Product page header (21:9) and the 16:9 universal asset |
| `search-results/` | 3840 × 2560 | Search results asset (3:2) |
| `preview/` | — | Contact sheet and safe-area overlays for review (don't upload) |

Safe areas come from Apple's App Store Connect Help, *Creative assets specifications* (checked 1 Dec 2026):
header 21:9 art safe area 1646 × 661 at (1097, 493); universal 16:9 1402 × 962 at (1921, 660); search 3:2 (at
3840 × 2560) 2168 × 1030 at (836, 765). Check the preview overlays in App Store Connect's preview tool too.

Fonts: SF Pro (the macOS system font) on CI; `layout.json` records the font files used.

## Changing the artwork

Headlines and supporting text are in `SHOTS` at the top of `compose.py`; colours come from
`ExactSize/DesignSystem/BrandPalette.swift`. Keep headlines short (two lines at most; the validator enforces it)
and never add prices, URLs or Apple trademarks.
