# Accessibility

`ExactSizeUITests/AccessibilityAuditTests.swift` runs `performAccessibilityAudit` (all audit types) on every primary screen in light mode, dark mode and AX-XL text. CI runs it as a **required gate** on the latest iOS simulator.

## Exemptions (`AuditPolicy.swift`)

A finding is exempt only when it is demonstrably not an app defect:

| Exemption | Evidence required |
|---|---|
| System tab bar / navigation-bar chrome | Element type or frame inside the system bar |
| Element occluded by the tab bar | Frames intersect (logged) |
| Inactive (disabled) controls | WCAG 1.4.3 exempts inactive components |
| Contrast false positives | Measured from screenshot pixels: ≥ 4.5:1 (logged as `AUDIT-MEASURE`) |

Every other finding fails the build. Contrast failures print a base64 PNG crop (`AUDITIMG` lines) so you can see the flagged pixels from the CI log.

## When you add a screen

1. Add `open<Screen>` navigation and three tests (light, dark, large text).
2. Use `Theme` colours. Body text should be `.primary` or `Theme.secondaryText`.
3. Give tappable controls at least 44×44 pt and an `accessibilityIdentifier` for tests.
4. Hide decorative images (`.accessibilityHidden(true)`). Combine row content (`.accessibilityElement(children: .combine)`).

The audit doesn't replace a manual VoiceOver, Voice Control and Switch Control pass on a device (see `RELEASE_CHECKLIST.md`).
