# Codemagic (TestFlight)

`codemagic.yaml` defines **ios-testflight** (template workflow, pointed at ExactSize): App Store Connect integration
`J2Intergration`, automatic signing for `uk.co.j2grows.exactsize` (team `98U55JP8YU`), build number = latest TestFlight
build + 1, IPA build, upload to TestFlight (not App Store). Tests run in GitHub Actions (`.github/workflows/ci.yml`).

## One-time setup

1. Apple Developer → Identifiers: register `uk.co.j2grows.exactsize`. No capabilities needed (no iCloud, no push,
   no entitlements file).
2. App Store Connect → New App: name ExactSize, bundle ID above, SKU `exactsize`, primary language English (UK).
   Set the price to £2.99 under Pricing and Availability.
3. Copy the app's **Apple ID** (App Information) into `APP_STORE_APPLE_ID` in `codemagic.yaml` and commit. The
   workflow stops with a clear message until this is set.
4. Codemagic: add the `j2grows-cmd/ExactSize` repository, confirm the team integration is named `J2Intergration`
   exactly, and select the branch containing `codemagic.yaml`.
5. Start **ios-testflight** manually. Download the IPA and logs from the build's artifacts.

See [the release checklist](RELEASE_CHECKLIST.md) for device testing and App Store setup.
