# Production readiness — ExactSize [VERSION]

_Date: [DATE] · Commit: [SHA]_

Record evidence, not intentions. Mark each row **Verified (CI)**, **Simulator only**, **Device required** or **Not done**, with a link to the CI run or note.

| Area | Status | Evidence |
|---|---|---|
| J2Core tests (Linux + macOS) | | |
| Unit tests (iOS latest + oldest available) | | |
| UI tests | | |
| Accessibility audit gate | | |
| Schema migration from previous release | | |
| Large data set performance | | |
| VoiceOver / Dynamic Type AX5 / Reduce Motion on device | | |
| iPad layouts | | |
| Oldest supported iOS on device | | |
| Privacy manifest and App Privacy answers match | | |
| Release build ignores test launch arguments | | |

## Known limitations
- [ ... ]

## Decision
[Ready / Not ready, and why.] CI being green isn't enough on its own; the "Device required" rows must be done before submission.
