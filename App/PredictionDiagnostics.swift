import Foundation

/// A replayable snapshot of prediction inputs. No photos, notes or account metadata.
struct PredictionDiagnostics: Encodable {
    struct ListEvaluation: Encodable {
        let listID: UUID
        let productsInHistory: Int
        let eligibleProducts: Int
        let cachedRecommendationCount: Int?
        let cachedRecommendationProductIDs: [UUID]?
        let eligibleCachedRecommendationCount: Int?
        let cacheState: CacheState
        let attempt: Attempt?
        let provider: GroceryDecisionProvider?
        let batchGeneratedAt: Date?
        let lastOutcome: String?
    }

    enum CacheState: String, Encodable {
        case missing, unverified, stale, empty, suppressed, displayable
    }

    struct Attempt: Encodable {
        enum Result: String, Encodable {
            case providerFailed, invalidOutput, superseded, persistenceFailed, savedEmpty, savedRecommendations
        }

        let trigger: String
        let provider: GroceryDecisionProvider
        let model: String
        let contractVersion: Int
        let requestCount: Int
        let requestBytes: Int
        let elapsedSeconds: TimeInterval
        let result: Result
        let returnedCount: Int?
        var reportedTokens: Int? = nil
        var meteredResponses: Int = 0
        var eligibleCount: Int? = nil
        var strategy: Int? = nil
        var changedIDs: Int? = nil
        var localEvidence: HouseholdEvidence.Audit? = nil
    }

    struct DraftSummary: Encodable {
        struct Entry: Encodable {
            let productID: UUID?
            let name: String
            let quantity: Int
            let unit: String?
            let included: Bool
        }
        let listID: UUID
        let createdAt: Date
        let alreadyConfirmed: Bool
        let entries: [Entry]
    }

    let schemaVersion = 3
    let generatedAt: Date
    let timeZoneIdentifier: String
    let appVersion: String
    let buildNumber: String
    let selectedListID: UUID
    let storageError: String?
    let householdOutcomes: HouseholdObservation.Outcomes
    let shoppingData: ShoppingData
    let evaluations: [ListEvaluation]
    let cachedDrafts: [DraftSummary]

    init(data: ShoppingData, selectedListID: UUID, drafts: [ShoppingDraft] = [],
         now: Date = .now, appVersion: String = "", buildNumber: String = "",
         storageError: String? = nil, outcomes: [UUID: String] = [:],
         cacheValidity: [UUID: Bool] = [:], attempts: [UUID: Attempt] = [:]) {
        householdOutcomes = HouseholdObservation.outcomes(data.observations.filter { $0.list == selectedListID }, asOf: now)
        generatedAt = now
        timeZoneIdentifier = TimeZone.current.identifier
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.selectedListID = selectedListID
        self.storageError = storageError
        // Copy only fields useful for reproducing timing, quantities and exclusions.
        shoppingData = ShoppingData(lists: data.lists, products: data.products,
            items: data.items.map { value in
                var item = ShoppingItem(id: value.id, productID: value.productID,
                    quantity: value.quantity, addedAt: value.addedAt,
                    listID: value.listID, isUrgent: value.isUrgent)
                item.unit = value.unit
                item.sectionName = value.sectionName
                item.manualOrder = value.manualOrder
                return item
            }, purchases: data.purchases.map { value in
                var purchase = Purchase(id: value.id, productID: value.productID,
                    quantity: value.quantity, purchasedAt: value.purchasedAt,
                    sourceItemID: value.sourceItemID, listID: value.listID, wasUrgent: value.wasUrgent)
                purchase.unit = value.unit
                purchase.sectionName = value.sectionName
                purchase.originalOrder = value.originalOrder
                return purchase
            }, deferrals: data.deferrals)
        evaluations = data.lists.map { list in
            let context = GroceryDecisionContext(data: data, listID: list.id, now: now)
            let batch = data.decisionBatches.first { $0.listID == list.id }
            let eligibleCount = batch.map { context.suggestions(from: $0, in: data).count }
            let cacheState: CacheState
            switch (batch, cacheValidity[list.id]) {
            case (nil, _): cacheState = .missing
            case (_, nil): cacheState = .unverified
            case (_, false): cacheState = .stale
            case (let batch?, true):
                if batch.recommendations.isEmpty { cacheState = .empty }
                else { cacheState = eligibleCount == 0 ? .suppressed : .displayable }
            }
            return ListEvaluation(listID: list.id, productsInHistory: context.state.products.count,
                eligibleProducts: context.eligible.count, cachedRecommendationCount: batch?.recommendations.count,
                cachedRecommendationProductIDs: batch?.recommendations,
                eligibleCachedRecommendationCount: eligibleCount, cacheState: cacheState, attempt: attempts[list.id],
                provider: batch?.provider, batchGeneratedAt: batch?.generatedAt, lastOutcome: outcomes[list.id])
        }
        cachedDrafts = drafts.map { draft in
            DraftSummary(listID: draft.listID, createdAt: draft.createdAt,
                alreadyConfirmed: data.confirmedDrafts.contains(draft.token),
                entries: draft.entries.map {
                    DraftSummary.Entry(productID: $0.productID, name: $0.name,
                        quantity: $0.quantity, unit: $0.unit, included: $0.included)
                })
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}
