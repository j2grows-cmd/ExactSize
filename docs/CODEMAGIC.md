# Codemagic

`codemagic.yaml` defines one workflow, **ios-testflight**: it signs with the App Store Connect integration, sets the build number to one more than the latest TestFlight build, builds the IPA and submits it to TestFlight (not to the App Store). It doesn't run the test suite; GitHub Actions does that (`.github/workflows/ci.yml`).

## Set up the workflow

1. Add the repository in Codemagic as a native iOS app and select the branch containing `codemagic.yaml`.
2. Check the values in `environment`: `ios_signing.bundle_identifier` and `XCODE_PROJECT`/`XCODE_SCHEME` must match the Xcode app target, and `APPLE_TEAM_ID` your team. Set `APP_STORE_APPLE_ID` to the app's Apple ID from App Store Connect (App Information → Apple ID).
3. The workflow uses the App Store Connect API integration named in `integrations.app_store_connect`. That name must match the integration in your Codemagic team settings exactly.
4. Register the bundle ID in Apple Developer.
   This app uses no capabilities that need entitlements, so it has no entitlements file. Don't enable iCloud or Push Notifications on its App ID.
5. Start **ios-testflight** manually. Download the IPA and logs from the build's artifacts.

See [the release checklist](RELEASE_CHECKLIST.md) for device testing and App Store setup.
