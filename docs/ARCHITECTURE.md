# Architecture

```
ExactSize (SwiftUI app target)
 ├─ App/            AppConfiguration (all identifiers), AppFeature (gateable features), @main, AppEnvironment
 ├─ Persistence/    Models, VersionedSchema + migration plan, PersistenceController, ErrorCenter
 ├─ Services/       Purchases, backup, sync status, notifications, photos, storage checks, launch arguments
 ├─ Exports/        CSV export, PDF report builder and renderer
 ├─ DesignSystem/   Theme, generated BrandPalette, reusable views, charts
 └─ Features/       Screens
Packages/J2Core     Pure Swift (Foundation only), tested on Linux and macOS
```

## Rules

- **Logic that can be pure goes in J2Core** and gets tests that run on Linux: entitlement policy, backup format, CSV, recurrence and reminder planning, chart data preparation, report layout and pagination, number parsing and search. The app target holds framework glue only.
- **One `AppEnvironment`** owns long-lived services and injects them with `.environment(_:)`. `environment.gate` is the only place that answers "is this allowed?".
- **SwiftData models are CloudKit-compatible from day one:** every attribute has a default or is optional, relationships are optional with inverses, there are no `@Attribute(.unique)` constraints, and large blobs use `.externalStorage`.
- **Schema changes** add a new `VersionedSchema` and a `MigrationStage`. Add a test that opens a store written by the previous version.
- **Persistence failure is never fatal.** If the store can't open, the app runs on in-memory storage, says so, and disables restore.
- **Writes go through `saveOrReport`**, so failures reach the user instead of being swallowed.
- **Background work** uses `@ModelActor`. Views refresh from `@Query` or `modelDidSavePublisher`.
- **Permissions are requested in context**, never at launch. No module needs an Info.plist usage description: photos use the system picker, and notifications ask the first time a reminder is set.

## Accessibility

See `ACCESSIBILITY.md`.
