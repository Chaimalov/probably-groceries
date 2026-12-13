# Living Household engineering report

Base faea6bcdbd9bd5865fb7c53e988002cec4ef7b94. The [brief](LIVING-HOUSEHOLD.md) supersedes AGENTS' historical local predictor and the PRD below it. No new roadmap dependency.

## Baseline and plan

1. Preserve v2 as control. [Context](../App/GroceryDecision.swift) uses 500 check-offs / 180 days, UTC days, latest representative of reviewed links, up to five matching amounts. Active and deferred identities and normalized names are excluded. [Client](../App/GroceryDecisionClient.swift) compares bounded group winners and refills the winning group up to five. At 137 eligible Jev products that means six groups, 1 request for all empty, up to 11 including details. The old local limit counts 20 **saved** batches per UTC day. The available historical export has check-offs but no decision batches, historical exposures or matched live responses. The previous Python benchmark ranks last dates only. C precision, recall and actual usage unavailable.
2. Extend the existing context off the rendering path, distinguish manual removals, derive memory from corrected check-offs. Reuse [sync](../App/SyncJournal.swift) records and [Living List](../App/LivingList.swift) projection. Stable cycle IDs use list, product and last purchase. Adoption creates a real item, purchase writes a separate event, undo removes its effect. Suppression lasts 72h, refresh freshness 6h, projection TTL 7 days. Watch offline commands revalidate cycle, widgets and Siri use the existing store. Never infer visibility from a batch.
3. Bound requests before transport, preserve sponsorship, debounce and claim. Validate via host domain tests, rolling replay and PR build. Release only safe infrastructure until V06 passes. No additional paid shadow traffic.

## Runtime and evaluation boundaries

Only v2 decisions can surface in this release. The internal publish constant in [HouseholdEvidence](../App/HouseholdEvidence.swift) stays false. At an authorized refresh the app derives v1 memory locally on a utility task and exports only its counts and encoded size in diagnostics. No extra shadow requests. The wire switches to D only after review of matched results, consent, and a separate tested build. Revert the constant to restore C. The guard test intentionally fails if enabled without updating the gate. Old decision batches, purchases and deferrals decode without migration. The local log is optional and bounded to 1,024 observations within 180 days, excluded from CloudKit and diagnostics except aggregate outcomes. Downgrading can discard optional metadata. Device timestamps reflect observation, not receipt validation. Source refers to the observing path. A remote action's original device and view exposure may be unknown.

A list, the as-of time and the identity projection define a rebuild. Stable event IDs deduplicate arrivals. Unavailable quantities are omitted. The control's existing one-unit display default remains separate from historical evidence. Current intervals are censored, excluded from completed gaps. The descriptive median date requires two completed gaps and may already be past. It is not a deadline. Weekly counts require repetition. Hebrew calendar context carries no inference of annual recurrence. Association lift can be computed as joint × all / (active × own). High-quantity conditional medians need at least two matching completed intervals. Invalidation uses store mutation, consent generation, list, time zone, local date, digest and shared batch comparison. A full rebuild avoids maintaining a second mutable profile database.

[Replay](../Tests/HouseholdReplay.swift) accepts ordered availability, reversal and purchase inputs plus digest-bound C and D recordings. It reconstructs an anonymous purchase-only catalog at each origin. Current aliases and current list state are excluded. Missing recordings count as unpaired. Empty responses count as abstention. Synthetic provider choices verify plumbing only. Production Swift tests run via `python3 scripts/test_domain.py` on macOS. [Fixtures](../Tests/HouseholdTests.swift) fix days 0–41 as warm-up, 42–76 validation, 84–126 held out, and drop incomplete windows. Baselines use trip counts (A), 28-day decay times capped elapsed / typical interval with quantity conditioning (B), and a two-interval shrinkage sensitivity check toward the median of product medians. This pooled duration is experimental only. No survival fit, calibrated probabilities, Brier score or availability hypothesis. No threshold tuned on test. Episode precision credits at most one hit per continuous run of predictions. Origins overlap.

Run `python3 scripts/household_audit.py /private/path/to/export.json` locally for older purchase-only exports. The independent Python reference uses local midnight, days 0–20 warm-up, 21–34 validation and 35 onward test. Filters by list, 180 days and observed purchase ID. No aliases, present-day catalog, active rows or feedback are backfilled. The snapshot cannot recover deleted records or their original arrival times. The results are retrospective proxies. The script reports aggregate ratios only, suppresses paired week intervals below 28 origins and never calls a service. Keep all real exports and their results out of Git and CI.

## Verification and traceability

Links below point to the implementation and tests. "Implemented" means code exists with the stated limitations. "Blocked" refers to outstanding evidence or unfinished scope. "Verified" refers only to the specified check.

| ID | Status | Evidence and limits |
|---|---|---|
| P01 | verified | [Store](../App/ShoppingStore.swift) No view, typography, gesture, widget or Watch UI changes in diff. |
| P02 | verified | [Memory](../App/HouseholdEvidence.swift) Inputs limited to shopping data and local calendar. |
| P03 | verified | [Control](../Tests/GroceryDecisionTests.swift) Stable projection and concurrent adoption tests. |
| P04 | verified | [Client](../App/GroceryDecisionClient.swift) Only provider labels enter the shared batch. A/B are test-only. |
| P05 | implemented | [Models](../App/Models.swift) Optional decoding, existing settings and sync envelope. |
| A01 | verified | [Report](HOUSEHOLD-REPORT.md) Base and roadmap reviewed. Old local prediction advice superseded. |
| A02 | implemented | [Store](../App/ShoppingStore.swift) Store, lifecycle and diagnostics audit above. Historical view state unavailable. |
| A03 | implemented | [Spec](LIVING-HOUSEHOLD.md) Contract, baseline, rollout plan and this matrix. |
| D01 | implemented | [Log](../App/HouseholdObservation.swift) Local change capture including sync, Siri and Watch. Widget source, actual exposure and original remote actor unknown. Expiry observed during replacement only. |
| D02 | implemented | [Tests](../Tests/HouseholdTests.swift) Deduplication, observed time and reversals. No synthetic legacy backfill. |
| D03 | implemented | [Identity](../App/ProductLearning.swift) Existing reviewed groups and compatible units. Historical replay omits later aliases. |
| D04 | verified | [Tests](../Tests/HouseholdTests.swift) Unit mismatch and ambiguous multiple rows excluded from amount statistics. |
| D05 | implemented | [Context](../App/GroceryDecision.swift) Per-list input, no cross-list suppression. |
| E01 | implemented | [Memory](../App/HouseholdEvidence.swift) Counts, day windows, deviation, recent gap and decay. |
| E02 | implemented | [Memory](../App/HouseholdEvidence.swift) Conditional intervals, observed choices and unknown ambiguous quantities. |
| E03 | implemented | [Tests](../Tests/HouseholdTests.swift) DST, local weekday and Hebrew date. No learned annual holiday inference. |
| E04 | implemented | [Memory](../App/HouseholdEvidence.swift) Joint and marginal trip counts with active identities. |
| E05 | implemented | [Log](../App/HouseholdObservation.swift) Placement, conversion, edit and reversal facts, exposure unknown. |
| E06 | implemented | [Context](../App/GroceryDecision.swift) Typed memory and two recent samples. Oversized challenger uses scoped pages. |
| T01 | implemented | [Replay](../Tests/HouseholdReplay.swift) Compare typical intervals and pooled durations. No probability release. |
| T02 | implemented | [Memory](../App/HouseholdEvidence.swift) Current gap excluded. No parametric distribution or unsupported tail estimate. |
| T03 | verified | [Memory](../App/HouseholdEvidence.swift) No confidence or stock probability exposed. |
| M01 | implemented | [Memory](../App/HouseholdEvidence.swift) Derived profile keyed by batch scope, digest, time and version. No stored semantic hypotheses. |
| M02 | verified | [Tests](../Tests/HouseholdTests.swift) Placement alone cannot create a purchase. |
| M03 | implemented | [Service](../App/GroceryDecisionService.swift) Rebuild from source and shared batch cache. No incremental feature cache. |
| M04 | implemented | [Memory](../App/HouseholdEvidence.swift) Low-support fields omitted. No sensitive inferences. |
| C01 | implemented | [Client](../App/GroceryDecisionClient.swift) Same provider adapters and consent. Live credentials unavailable. |
| C02 | implemented | [Client](../App/GroceryDecisionClient.swift) Scoped bounded choices, manual activity and prior system choices distinguished. |
| C03 | implemented | [Client](../App/GroceryDecisionClient.swift) Provider detail round or existing safe quantity default. No fabricated reason. |
| C04 | implemented | [Control](../Tests/GroceryDecisionTests.swift) Multi-group winner comparison and paged coverage. Exhaustion fails entire batch. |
| C05 | implemented | [Service](../App/GroceryDecisionService.swift) Provider, digest, generation, timestamp, TTL and strict detail validation. |
| L01 | implemented | [Living](../App/LivingList.swift) Existing projection, ownership and last-purchase IDs preserved. |
| L02 | implemented | [Store](../App/ShoppingStore.swift) Manual removal now distinct from rejection. Same three-day suppression. |
| L03 | implemented | [Living](../App/LivingList.swift) Seven-day expiry and live suppression. No new rank-driven reorder. |
| L04 | blocked | [Watch](../Tests/WatchShoppingTests.swift) Host coverage present. Cross-account device parity pending. |
| R01 | implemented | [Service](../App/GroceryDecisionService.swift) Debounce, generation and watermark validation at transport and commit. |
| R02 | implemented | [Service](../App/GroceryDecisionService.swift) Existing background opportunity and foreground scheduling retained. |
| R03 | implemented | [Budget](../App/HouseholdEvidence.swift) 4 cycles and 24 forecast HTTP attempts per sponsor device/list/local day, legacy cap retained. Conditional shared lease, no global cross-device quota. Reported tokens counted, no token tariff limit. |
| R04 | implemented | [Client](../App/GroceryDecisionClient.swift) Existing Keychain, ephemeral labels, bounded evidence and aggregate diagnostics. |
| R05 | implemented | [Diagnostics](../App/PredictionDiagnostics.swift) Attempt totals, bytes, metering coverage, latency, changed IDs, strategy and local support. |
| V01 | implemented | [Replay](../Tests/HouseholdReplay.swift) Shared production context and digest-bound recorded provider interface. |
| V02 | blocked | [Replay](../Tests/HouseholdReplay.swift) A/B and pooled duration measured. Authentic C/D and live ablation unavailable. |
| V03 | implemented | [Audit](../scripts/household_audit.py) Chronological splits and censoring. Historical data is purchase-only. |
| V04 | implemented | [Replay](../Tests/HouseholdReplay.swift) Numerators, denominators, episodes, abstentions, comparable MAE, lead time and churn. |
| V05 | implemented | [Log](../App/HouseholdObservation.swift) Local placement-based proxy, no causal claims. Longitudinal measurement pending. |
| V06 | blocked | [Memory](../App/HouseholdEvidence.swift) No paired live provider evidence. D publication disabled. |
| Q01 | implemented | [Tests](../Tests/HouseholdTests.swift) Recurrence, quantities, one-offs, changes, ambiguous trips and DST. Annual routine unproven. |
| Q02 | implemented | [Control](../Tests/GroceryDecisionTests.swift) Mock transport errors, paging, cap, untrusted names, invalid responses, budget tests. Live failures unverified. |
| Q03 | blocked | [Watch](../Tests/WatchShoppingTests.swift) Host convergence tests. Physical two-account, revoke and reinstall checks pending. |
| Q04 | implemented | [Simulator](https://github.com/Chaimalov/probably-groceries/actions/runs/49149351425/job/151193595844) passed fidelity and stable check-off. [Physical checks](LIVING-LIST.md) remain. |
| Q05 | implemented | [Tests](../Tests/HouseholdTests.swift) Late arrival, unknowns, empty replies, reversal, repeated predictions and deterministic rebuild. |
| S01 | verified | [Report](HOUSEHOLD-REPORT.md) Baseline audit and reproducible experiments. |
| S02 | implemented | [Service](../App/GroceryDecisionService.swift) Local shadow plus gated D adapter and existing list path. |
| S03 | implemented | [Tests](../Tests/HouseholdTests.swift) See CI and experiment section. Real quality gate remains closed. |
| S04 | verified | [Processing and assignment](https://github.com/Chaimalov/probably-groceries/actions/runs/49151288963/job/151201520865) confirmed both groups. |

## Experiment log

[CI 49148803944](https://github.com/Chaimalov/probably-groceries/actions/runs/49148803944) at 4035bf4173cd2c7ad1842ddf110120f2bbe90622 passed 83 host tests and compiled iOS and Watch. Synthetic locked test results below use a five-item cap. Entries are hits / emissions / eligible purchases.

| Horizon | A | B | Pooled | Complete origins |
|---|---|---|---|---|
| 3 days | 102 / 200 / 150 | 123 / 200 / 150 | 123 / 200 / 150 | 40 |
| 7 days | 172 / 180 / 268 | 180 / 180 / 268 | 180 / 180 / 268 | 36 |
| Next basket | 44 / 205 / 71 | 56 / 205 / 71 | 57 / 205 / 71 | 41 |

Seven-day churn (sum of consecutive symmetric differences) was 10, 76 and 84 respectively. Highly periodic synthetic demand rewards recurrence and overstates predictability. Pooling had no seven-day hit advantage over B and increased turnover. Keep conditional intervals descriptive, leave pooling out of the production adapter and withhold probabilities. A and B always emitted five here. D can return none. Provider C/D quality, exposure bias, paired uncertainty and dollar cost remain unmeasured. No paid shadow calls. Subsequent changes add oversized-context paging and observation lifecycle checks. See [PR 54](https://github.com/Chaimalov/probably-groceries/pull/54) for final checks and [release workflow](https://github.com/Chaimalov/probably-groceries/actions/workflows/testflight.yml) for processing and assignment.


## Release verification • 13 December 2026

- [PR 54 final checks](https://github.com/Chaimalov/probably-groceries/actions/runs/49149351425) at 8f080eaaaedec8a73ba436441a4e3fdc6a8dec37 passed 85 domain tests, iOS and watchOS compilation, and testRemindersFidelityAndStableCheckoff on the iPhone simulator.
- [Main checks](https://github.com/Chaimalov/probably-groceries/actions/runs/49151102901) at 55820a4d60c3576c42c351df5beaca4165ef5d45 passed 85 tests with zero failures.
- [TestFlight 0.1.0 (98)](https://github.com/Chaimalov/probably-groceries/actions/runs/49151288963) processed VALID. Internal and external beta testing active. Both existing groups confirmed, one external. Availability does not imply installation.
- Release includes local evidence audit, bounded transport, feedback capture and stricter batch handling. Strategy C remains live. V06 blocks publication of D. No real diagnostics or household-level results are committed.
