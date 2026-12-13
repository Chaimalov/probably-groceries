# Living Household engineering report

Base faea6bcdbd9bd5865fb7c53e988002cec4ef7b94. The [brief](LIVING-HOUSEHOLD.md) supersedes AGENTS' historical local predictor and the PRD below it. No new roadmap dependency.

## Baseline and plan

1. Preserve v2 as control. [Context](../App/GroceryDecision.swift) uses 500 check-offs / 180 days, UTC days, latest representative of reviewed links, up to five matching amounts. Active and deferred identities and normalized names are excluded. [Client](../App/GroceryDecisionClient.swift) compares bounded group winners and refills the winning group up to five. At 137 eligible Jev products that means six groups, 1 request for all empty, up to 11 including details. The old local limit counts 20 **saved** batches per UTC day. No individual forecasts, historical exposures, or matched live responses supplied. The previous Python benchmark ranks last dates only. C precision, recall and actual usage unavailable.
2. Extend the existing context off the rendering path, distinguish manual removals, derive memory from corrected check-offs. Reuse [sync](../App/SyncJournal.swift) records and [Living List](../App/LivingList.swift) projection. Stable cycle IDs use list, product and last purchase. Adoption creates a real item, purchase writes a separate event, undo removes its effect. Suppression lasts 72h, refresh freshness 6h, projection TTL 7 days. Watch offline commands revalidate cycle, widgets and Siri use the existing store. Never infer visibility from a batch.
3. Bound requests before transport, preserve sponsorship, debounce and claim. Validate via host domain tests, rolling replay and PR build. Release only safe infrastructure until V06 passes. No additional paid shadow traffic.
