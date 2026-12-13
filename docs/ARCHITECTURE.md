# Architecture sketch

## Targets and modules

- **iPhone app:** SwiftUI views and actions.
- **Shared core:** domain models, repository protocol, prediction engine, event corrections, widget snapshot builder.
- **Widget extension:** reads a small shared snapshot and invokes App Intents to write actions through shared storage.
- **Decision providers** use bounded choices. Offline projection reuses authorized cached batches. [Household evidence](HOUSEHOLD-REPORT.md) is local shadow only.

Target iOS 27. Keep a local store as the responsive source for app actions and use an App Group shared container for widget access. Choose SwiftData versus a small SQLite/store implementation after testing extension reads and App Intent writes on a device. Avoid assuming the widget can directly share an app process or live bindings. Use CloudKit for personal device sync and household sharing; the exact split between private-database sync and shared records must preserve one list across the user's and wife's separate Apple Accounts.

## Event-oriented domain

| Entity | Key fields | Purpose |
| --- | --- | --- |
| StoreList | stable ID, display name | Separate shopping destination, default “קניות” for legacy data |
| Product | stable ID, display name, normalized name, default quantity, optional department/category | Household identity and autocomplete |
| ListEntry | ID, store ID, product ID, quantity, urgent, createdAt, status | Active user-owned shopping intent |
| PurchaseEvent | ID, store ID, product ID, quantity, purchasedAt, source entry ID | Immutable-ish learning signal; corrections remain possible |
| SuggestionFeedback | ID, product ID, action, timestamp, snoozeUntil | Accept/defer/dismiss outcome |
| GroceryDecisionBatch | list ID, revision, recommendations, quantities, generatedAt | Shared bounded selections with live suppression |

Use stable identifiers and explicit timestamps. For a mistaken check-off, reverse or delete the corresponding event and restore the list entry; rederive predictions. Avoid merging separate purchases on the same day without an explicit rule. Make actions idempotent by event ID so widget and app interactions cannot double record.

The exact check-off timestamps also teach aisle order: derive relative order within each shopping trip from `PurchaseEvent.purchasedAt`, then sort list entries and suggestions using recent trip positions. This is derived data, not a separate order field to sync.

Store IDs scope list entries, purchases, deferrals, predictions and route order. Department and category live on the shared product, urgency on the active entry; urgency displays a flag and never changes sorting. Undo restores urgency from the purchase event. Decode records without new fields into the default “קניות” list so existing on-device data survives updates. The grouping switch groups by department and category for presentation, leaving route order available.

## Data flow

```mermaid
flowchart TD
  A[SwiftUI actions] --> B[Local repository]
  W[Widget App Intents] --> B
  B --> C[Purchase and feedback events]
  C --> P[Scoped context]
  P --> J[Decision provider]
  J --> S[Validated batch]
  P --> M[Local evidence audit]
  S --> A
  S --> W
```

The diagram describes logical flow, not direct synchronous calls across processes. Persist a widget-readable snapshot in the App Group and request a timeline reload after changes. Refresh predictions when app opens, after purchase/feedback changes and at a conservative scheduled interval; widgets display the most recent safe snapshot.

## Personal iCloud sync

### Personal device sync

Sync Products, ListEntries, PurchaseEvents and SuggestionFeedback across the user's iPhone and iPad. Use stable record IDs, idempotent writes, explicit tombstones/corrections, and a clear conflict rule; keep prediction snapshots derived and regenerate them locally. The local store remains usable without an iCloud account or network, with pending edits retained until sync resumes. Handle account changes and recoverable sync failures without discarding local data.

The first implementation stores a `sync-journal.json` beside `shopping.json`. It records one revision per list, product, active item, purchase, and deferral; deletions and purchase undo keep tombstones. Foreground sync queries the private `Groceries` zone in `iCloud.com.chaimalov.probablygroceries`, merges by revision time, then uploads outstanding local revisions. Separate entity IDs keep independent offline additions; simultaneous edits to the same entity use last modification time. On an Apple Account switch, syncing stops and the local data stays on the device. A retry is available from the overflow menu. The journal is local persistence, not a replacement for the shopping file.

This first pass fetches when the app becomes active or a local edit happens. It does not yet include background push handling or photo file transfer; image metadata may appear on another device before its bytes are there. These and an iPhone+iPad offline convergence check remain acceptance work for #11. Before a TestFlight build can use CloudKit, enable the capability and container on the App ID, create the `ShoppingEntity` record type (`modifiedAt` Date, `payload` Bytes, `deleted` Int) in the development schema, then deploy the schema to production. TestFlight uses the production environment. Never copy personal records into a public database.

### Household sharing

The user's wife has a separate Apple Account and must see and edit the same household list. Use CloudKit sharing (for example CKShare) with an invite/accept flow, participant access in the shared database, and a defined owner/participant model. Specify how the owner's iPhone and iPad see the shared household data alongside personal CloudKit sync; avoid creating divergent copies of the list. Validate invite acceptance, initial sync, offline add/check-off/undo on both accounts, reconnect convergence, and owner revocation/recovery. Enabling the iCloud capability and testing signed CloudKit access requires an active Apple Developer Program membership with admin access. No personal purchase data or Jev key goes in git.

The household share with the wife's separate Apple Account is required for personal v1; retain issue #8 as a core branch. Additional household members and more complex permission management can wait.
