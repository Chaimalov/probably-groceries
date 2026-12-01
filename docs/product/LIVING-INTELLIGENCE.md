# Probably Groceries — Living Intelligence

The Decision Model makes semantic decisions. The app constructs context, validates and executes typed actions, and presents results. Preserve local-first shopping, SwiftUI, RTL, accessibility, and native interactions. Keep providers configurable and verify their capabilities before use.

## Investigation on main at f0e0b5e

- Build 91 exported 318 purchases, 176 products, 17 active items, 14 deferrals and zero learning links. The selected list reports 150 identities with qualifying history and 137 eligible. Its cached batch contained two recommendations. The other list reports eight eligible.
- The v2 exporter reconstructs ShoppingData and omits decisionBatches. It computes the count from the original snapshot. An empty exported array is therefore expected. The export cannot identify the two recommendations or tell whether either passed cache validation.
- The service reports a saved, nonempty batch as updated. Presentation separately validates the history revision, provider and lifetime, then drops active, deferred and repeated identities. A valid HTTP response cannot establish relevance.
- The separate product matching service explicitly excludes lists with decision recommendations enabled, so that service cannot learn identities for the selected list. Its local candidate retrieval is based on lexical distance. Recommendations only consume links already present in ShoppingData.
- Jev receives the same history for each request. For 137 eligible products the initial request contains six questions, and evaluating five recommendations can take ten serial HTTP calls. This is a worst-case bound, with actual counts depending on model output. The current response contract provides product labels without explanations or suggested amounts.
- Route ordering currently weights recent check-off positions and infers trips from pauses. The timestamps and section names are evidence. They do not prove physical aisle order or distinguish between different stores using one list.
- History, active rows and links are separate concerns. The sync journal stores purchase and product records independently. Siri, recipe imports, Watch and widget actions must be checked against the same preservation and permissions requirements.
- Build manifests currently specify iOS 27. Supporting iOS 26 requires a separate availability audit of the current code and toolchain before lowering the target.

The actual relevance of the two cached suggestions, the live Jev capability and the effect of alternative models require further evidence. Four exact-name duplicate groups exist across the export. None occur within the selected list when scoped to products cited by its active rows and purchases. Exact-name counts do not measure semantic duplication.

## Evaluation baseline

Run `python3 scripts/evaluate_recommendation_baseline.py PATH_TO_DIAGNOSTICS`. Over four disjoint seven-day holdouts, a five-product recency benchmark achieved macro precision@5 of 0.300, recall of 0.040 and nDCG@5 of 0.281. All four folds supply five results, so precision equals precision@5. This benchmark uses purchase IDs and timestamps available at each cutoff. It ignores the current catalog, learned aliases, active rows and deferrals to avoid reading current state into the past. Different IDs for one item can suppress a true hit. A recommendation can be useful even if a purchase never happens in the holdout.

Proposed gate before tuning live prompts. Compare providers over the same folds, report both benchmark and live current-system results, and target precision@5 above 0.30 and nDCG@5 above 0.281 with recall at least 0.040 on this fixture. Keep no false auto-merges on the hand-labeled protected distinctions fixture. Keep all historical purchase events intact. Reassess the numeric targets on additional holdouts because four windows are a small sample.

## Requirements and sequence

| IDs | Scope and acceptance | Status |
| --- | --- | --- |
| INT-001, INT-002, INT-003, INT-004 | Model-only semantic decisions, ordinary workflow, native UI, provider selection and verified capabilities. | Existing recommendation path mapped. |
| AUD-001, AUD-002, AUD-003 | Audit existing paths, verify export, distinguish findings from hypotheses and establish baseline. | Export and evaluation-only baseline measured. Existing-provider quality unmeasured. |
| ENG-001, ENG-002, ENG-003, ENG-004, ENG-005 | Shared intelligence layer, scoped/versioned evidence and household memory, constrained action contract, permission checks, revisioning, idempotency, bounded repair, transactions and undo. | Pending. |
| ID-001, ID-002, ID-003, ID-004, ID-005 | Resolve aliases, typos and canonical identities, preserve old IDs and all history, protect distinct variants, replayable dry run on copies before writes. | Pending. No merges applied. |
| LST-001, LST-002, LST-003, LST-004 | Repair rushed lists, preserve quantity intent, unify capture sources, persist immediately, defer changes during interactions. | Pending. |
| RTE-001, RTE-002, RTE-003, RTE-004, RTE-005 | Capture check-off evidence as needed, learn per store from repeated trips, prefer existing sections and respect manual edits. | Existing signals identified. Model-based learning pending. |
| PRD-001, PRD-002, PRD-003, PRD-004, PRD-005 | Canonical evidence and memory, reason and optional quantity, inline recommendations with explicit add/dismiss, feedback, batched refresh. | Existing flow audited. Quality changes pending. |
| SAF-001, SAF-002, SAF-003 | Evidence gates, reversible actions, approval for ambiguous operations, journal and undo, no history destruction, untrusted input treated as data. | Pending. |
| SYN-001, SYN-002, SYN-003, SYN-004 | Household-scoped sync, concurrent safety, permissions and version compatibility including Watch, Widgets, Siri and recipe import. | Pending. |
| API-001, API-002, API-003, API-004 | Provider verification, distinct error classes, measure requests and usage, deduped work and offline continuity. | Diagnostics measure attempted requests, payload bytes and elapsed time. Live capability and cost pending. |
| OBS-001, OBS-002, OBS-003 | Diagnose trigger, provider, context, output, rejection, storage, sync and feedback. Keep credentials out and require explicit export. Separate HTTP, validity, usefulness and execution. | Export v3 adds local latest-attempt stage, model/contract and cache validity/displayability. Per-action journal, sync and feedback tracing pending. |
| TST-001, TST-002, TST-003 | Hand-labeled identity fixtures, quantity-intent and capture tests, held-out store route evidence. | Pending. |
| TST-004, TST-005, TST-006 | Historical holdouts, model comparison, ranking and safety metrics. | Recency benchmark only. No measured model improvement. |
| TST-007 | CloudKit, concurrent/offline edits, Siri, recipes, Watch, widgets, migrations, performance, RTL, accessibility, undo and recovery. | Pending. Cache export regression coverage added. |
| Delivery | Full review, data migration dry run, recovery, merge and signed TestFlight distribution. | This slice does not write new durable app data. Full release requirements remain open. |

After establishing live capability and baseline evidence, build the list-scoped canonical identity and actions on top of existing records. Run reviewed dry runs on data copies before any application. Test concurrent changes and shared-list access before syncing learned results. Then unify capture, route/classification and recommendation contexts. Verify separately on device before merging a migration or deploying it.
