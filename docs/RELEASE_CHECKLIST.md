# Release checklist

Run the unsigned tests first and set up signing using [the Codemagic guide](CODEMAGIC.md).

## One-time setup (Apple Developer account required)

- [ ] `DEVELOPMENT_TEAM` is set (98U55JP8YU) and `APP_STORE_APPLE_ID` is set in `codemagic.yaml`.
- [ ] Price £2.99, Data Not Collected, Photo & Video category.
- [ ] Privacy policy and support page are live at the configured URLs (https://j2studio.co.uk/apps/exactsize/privacy/, https://j2studio.co.uk/support/#exactsize) and match `PrivacyPolicyView` (source text: `PRIVACY_POLICY.md`).

## Before every release

### Code and quality
- [ ] CI is green on the release commit, including the accessibility audit gate.
- [ ] Archive a Release build and confirm `-J2*` UI-test launch arguments have no effect.
- [ ] Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`.
- [ ] No user data in logs. Only non-personal strings use `privacy: .public`.

### Physical device (CI can't cover these)
- [ ] Fresh install; import from Photos (HEIC, Live Photo, ProRAW, panorama) and Files (iCloud Drive file not yet downloaded).
- [ ] Save to Photos permission prompt (allow and deny), Save to Files, Share, ZIP to Mail/Files.
- [ ] 48 MP photo and a 50-photo batch: no memory warning or termination; cancel mid-batch.
- [ ] Upload a result to a real size-limited form (e.g. a 100 KB limit) and confirm it is accepted.
- [ ] The oldest supported iOS (GitHub's runners have no iOS 17 simulator).
- [ ] VoiceOver, Dynamic Type at AX5, Reduce Motion, Increase Contrast, dark mode, iPad layouts.

### App Store Connect
- [ ] Screenshots, description and keywords from `APP_STORE_LISTING.md` (shot list in `SCREENSHOTS.md`).
- [ ] App Privacy: **Data Not Collected** (if still true).
- [ ] Age rating; export compliance (`ITSAppUsesNonExemptEncryption = NO`).
- [ ] Archive → validate → TestFlight → submit.

### After release
- [ ] Watch Xcode Organizer crashes weekly for the first month.
- [ ] Tag the release (`v1.0.0`).
