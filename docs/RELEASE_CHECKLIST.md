# Release checklist

Run the unsigned tests first and set up signing using [the Codemagic guide](CODEMAGIC.md).

## One-time setup (Apple Developer account required)

- [ ] `DEVELOPMENT_TEAM` is set (generator option `developmentTeam`).
- [ ] Privacy policy and support page are live at the configured URLs (https://j2grows.co.uk/exactsize/privacy, https://j2grows.co.uk/exactsize) and match `PrivacyPolicyView`.

## Before every release

### Code and quality
- [ ] CI is green on the release commit, including the accessibility audit gate.
- [ ] Archive a Release build and confirm `-J2*` UI-test launch arguments have no effect.
- [ ] Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`.
- [ ] If the schema changed: new `VersionedSchema`, migration stage, and a migration test against a store from the previous release.
- [ ] No user data in logs. Only non-personal strings use `privacy: .public`.

### Physical device (CI can't cover these)
- [ ] Fresh install, then an upgrade install over the previous App Store version with data intact.
- [ ] The oldest supported iOS (GitHub's runners have no iOS 17 simulator).
- [ ] VoiceOver, Dynamic Type at AX5, Reduce Motion, Increase Contrast, dark mode, iPad layouts.

### App Store Connect
- [ ] Screenshots, description and keywords from `APP_STORE_LISTING_TEMPLATE.md`.
- [ ] App Privacy: **Data Not Collected** (if still true).
- [ ] Age rating; export compliance (`ITSAppUsesNonExemptEncryption = NO`).
- [ ] Archive → validate → TestFlight → submit.

### After release
- [ ] Watch Xcode Organizer crashes weekly for the first month.
- [ ] Tag the release (`v1.0.0`).
