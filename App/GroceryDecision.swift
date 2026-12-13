import Foundation

enum GroceryDecisionProvider: String, Codable, CaseIterable, Identifiable {
    case openAI, jev

    var id: String { rawValue }
    var title: String { self == .openAI ? "OpenAI Decisions" : "Jev · OpenRouter" }
    var model: String { self == .openAI ? "gpt-6-luna" : "typesafe/jev-1.13" }
    var endpoint: URL {
        URL(string: self == .openAI ? "https://api.openai.com/v1/decisions"
            : "https://openrouter.ai/api/alpha/decisions")!
    }
    var choiceLimit: Int { self == .openAI ? 255 : 24 }
    var questionLimit: Int { self == .openAI ? 400 : 20 }
}

enum GroceryRecommendationReason: String, Codable {
    case recurringPurchase, boughtWithActiveItem

    var displayText: String {
        switch self {
        case .recurringPurchase: return "נקנה בכמה מועדים בעבר"
        case .boughtWithActiveItem: return "נקנה ביום שבו נקנה גם מוצר מהרשימה"
        }
    }

    var instruction: String {
        switch self {
        case .recurringPurchase: return "The product was purchased on multiple distinct days."
        case .boughtWithActiveItem: return "It was previously purchased on the same day as a currently active product."
        }
    }
}

struct GroceryDecisionBatch: Codable, Equatable {
    var listID: UUID
    var revision: String
    var generatedAt: Date
    var provider: GroceryDecisionProvider
    var sponsor: String
    var sponsorID: String
    var recommendations: [UUID]
    // Old batches decode, but lack the evidence digest for this contract.
    var historyRevision: String? = nil
    var reasons: [UUID: GroceryRecommendationReason]? = nil
    var forecast: Forecast? = nil
    struct Forecast: Codable, Equatable {
        let model: String
        let schema: Int
        let strategy: Int
        let generation: UUID
        let asOf: Date
        let digest: String
        let validUntil: Date
        let eligible: Int
        let empty: Bool
    }
    var suggestedQuantities: [UUID: Int]? = nil
}

struct GroceryDecisionContext {
    struct Event: Codable, Equatable {
        var day: Int
        var quantity: Int
        var unit: String?
    }
    struct ProductEvidence: Codable, Equatable {
        var label: String
        var name: String
        var unit: String?
        var events: [Event]
        var linkedNames: [String]? = nil
        var lastDeferredDay: Int? = nil
    }
    struct State: Codable {
        var memory: HouseholdEvidence? = nil
        var priorSystemChoices: [String]? = nil
        var pageOfTotalProducts: Int? = nil

        func page(labels: Set<String>) -> Self {
            var subset = self
            subset.pageOfTotalProducts = products.count
            subset.products = products.filter { labels.contains($0.label) }
            let otherActive = products.filter { active.contains($0.label) && !labels.contains($0.label) }
            subset.activeWithoutHistory += otherActive.map(\.name)
            subset.active = active.filter { labels.contains($0) }
            subset.deferred = deferred.filter { labels.contains($0) }
            subset.priorSystemChoices = priorSystemChoices?.filter { labels.contains($0) }
            if var memory {
                memory.byLabel = memory.byLabel.filter { labels.contains($0.key) }
                subset.memory = memory
            }
            return subset
        }
        var today: Int
        var products: [ProductEvidence]
        var active: [String]
        var deferred: [String]
        var activeWithoutHistory: [String]
        var deferredWithoutHistory: [String]
    }
    static let version = 2
    static let maxRecommendations = 5
    static let lifetime: TimeInterval = 6 * 3600

    let state: State
    let productIDs: [UUID]
    let eligible: [String]
    private let quantities: [UUID: Int]
    private let quantityOptions: [UUID: [Int]]

    init(data: ShoppingData, listID: UUID, now: Date, evidence: Bool = false, zone: TimeZone = .current, fullWindow: Bool = false) {
        // Date and event bounds limit payload size. Every identity with an
        // event in the retained window is eligible, even after one purchase.
        let cutoff = now.addingTimeInterval(-180 * 86400)
        let purchases = data.purchases.filter {
            $0.listID == listID && $0.purchasedAt >= cutoff && $0.purchasedAt <= now && (1...9999).contains($0.quantity)
        }.sorted {
            $0.purchasedAt == $1.purchasedAt ? $0.id.uuidString < $1.id.uuidString : $0.purchasedAt > $1.purchasedAt
        }
        var seen = Set<UUID>()
        let retained = purchases.filter { seen.insert($0.id).inserted }.prefix(evidence || fullWindow ? purchases.count : 500)
        let groups = ProductLearning.groups(in: data, listID: listID)
        let products = Dictionary(data.products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var representatives: [UUID: UUID] = [:]
        var history: [UUID: [Event]] = [:]
        var options: [UUID: [Int]] = [:]
        func day(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 86400)) }
        for purchase in retained where products[purchase.productID] != nil {
            let id = representatives[purchase.productID] ?? purchase.productID
            for alias in groups[purchase.productID] ?? [purchase.productID] { representatives[alias] = id }
            if purchase.unit == products[id]?.preferredUnit {
                var amounts = options[id] ?? []
                if amounts.count < 5, !amounts.contains(purchase.quantity) {
                    amounts.append(purchase.quantity)
                    options[id] = amounts
                }
            }
            history[id, default: []].append(Event(day: day(purchase.purchasedAt),
                quantity: purchase.quantity, unit: purchase.unit.map { String($0.prefix(16)) }))
        }

        let active = Set(data.items.filter { $0.listID == listID }.map { representatives[$0.productID] ?? $0.productID })
        let activeNames = Set(active.compactMap { products[$0].map { GroceryCapture.normalize($0.name) } })
        let deferred = Set(data.deferrals.filter { $0.listID == listID && $0.until > now }
            .map { representatives[$0.productID] ?? $0.productID })
        let ids = history.keys.sorted { $0.uuidString < $1.uuidString }
        func namesWithoutHistory(_ ids: Set<UUID>) -> [String] {
            Array(ids.filter { history[$0] == nil }.compactMap {
                products[$0].map { String($0.name.prefix(48)) }
            }.sorted().prefix(100))
        }
        var deferDays: [UUID: Int] = [:]
        var dismissals = [UUID:Date]()
        for deferral in data.deferrals where deferral.listID == listID && deferral.origin != .manual {
            guard let recorded = deferral.recordedAt, recorded >= cutoff, recorded <= now else { continue }
            let representative = representatives[deferral.productID] ?? deferral.productID
            if evidence && deferral.origin == nil { continue }
            if deferral.origin != nil {
                dismissals[representative] = max(dismissals[representative] ?? .distantPast, recorded)
            }
            deferDays[representative] = max(deferDays[representative] ?? Int.min, day(recorded))
        }
        var labels: [UUID: String] = [:]
        var quantities: [UUID: Int] = [:]
        let productRows = ids.enumerated().compactMap { index, id -> ProductEvidence? in
            guard let product = products[id], let events = history[id] else { return nil }
            let label = "p\(index)"
            labels[id] = label
            let unit = product.preferredUnit.map { String($0.prefix(16)) }
            quantities[id] = options[id]?.first ?? 1
            let linkedNames = (groups[id] ?? []).subtracting([id]).compactMap {
                products[$0].map { String($0.name.prefix(48)) }
            }.filter { $0 != product.name }.sorted()
            return ProductEvidence(label: label, name: String(product.name.prefix(48)), unit: unit, events: events,
                linkedNames: linkedNames.isEmpty ? nil : Array(linkedNames.prefix(8)),
                lastDeferredDay: deferDays[id])
        }
        let activeLabels = active.compactMap { labels[$0] }.sorted()
        let deferredLabels = deferred.compactMap { labels[$0] }.sorted()
        let suppressed = active.union(deferred)
        let deferredNames = Set(deferred.compactMap { products[$0].map { GroceryCapture.normalize($0.name) } })
        var state = State(today: day(now), products: productRows, active: activeLabels, deferred: deferredLabels,
            activeWithoutHistory: namesWithoutHistory(active), deferredWithoutHistory: namesWithoutHistory(deferred))
        if evidence {
            if let batch = data.decisionBatches.first(where: { $0.listID == listID }),
               batch.generatedAt <= now, now.timeIntervalSince(batch.generatedAt) < 7*86400 {
                state.priorSystemChoices = batch.recommendations.compactMap { labels[$0] }.sorted()
            }
            state.memory = HouseholdEvidence(purchases: Array(retained), representatives: representatives,
                labels: labels, products: products, active: active, dismissals: dismissals,
                observations: data.observations.filter { $0.list == listID && $0.available >= cutoff },
                now: now, zone: zone)
            for index in state.products.indices {
                state.products[index].events = Array(productRows[index].events.prefix(2))
            }
        }
        self.state = state
        self.productIDs = ids
        self.eligible = ids.filter {
            guard !suppressed.contains($0), let product = products[$0] else { return false }
            let name = GroceryCapture.normalize(product.name)
            return !activeNames.contains(name) && !deferredNames.contains(name)
        }.compactMap { labels[$0] }
        self.quantities = quantities
        self.quantityOptions = options
    }

    func productID(for label: String) -> UUID? {
        guard let index = Int(label.dropFirst()), label == "p\(index)", productIDs.indices.contains(index) else { return nil }
        return productIDs[index]
    }

    func revisionData(includeSuppressions: Bool = true) throws -> Data {
        struct Revision: Encodable {
            let version = GroceryDecisionContext.version
            var productIDs: [UUID]
            var state: State
            var eligible: [String]?
        }
        var input = state
        if !includeSuppressions {
            input.active = []
            input.deferred = []
            input.activeWithoutHistory = []
            input.deferredWithoutHistory = []
            for index in input.products.indices { input.products[index].lastDeferredDay = nil }
        }
        return try Self.encoder.encode(Revision(productIDs: productIDs, state: input, eligible: includeSuppressions ? eligible : nil))
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    func accepts(_ batch: GroceryDecisionBatch, listID: UUID, historyRevision: String?,
                 provider: GroceryDecisionProvider?, now: Date) -> Bool {
        batch.listID == listID && historyRevision != nil && batch.historyRevision == historyRevision
            && (provider == nil || batch.provider == provider)
            && batch.generatedAt <= now && now.timeIntervalSince(batch.generatedAt) < Self.lifetime
    }

    func supportedQuantities(for productID: UUID) -> [Int] {
        quantityOptions[productID] ?? []
    }

    func supportedReasons(for productID: UUID) -> [GroceryRecommendationReason] {
        guard let index = productIDs.firstIndex(of: productID) else { return [] }
        let days = Set(state.products[index].events.map(\.day))
        let activeLabels = Set(state.active)
        let activeDays = Set(state.products.lazy.filter { activeLabels.contains($0.label) }
            .flatMap(\.events).map(\.day))
        var reasons: [GroceryRecommendationReason] = []
        if days.count > 1 { reasons.append(.recurringPurchase) }
        if !days.isDisjoint(with: activeDays) { reasons.append(.boughtWithActiveItem) }
        return reasons
    }

    func suggestions(from batch: GroceryDecisionBatch, in data: ShoppingData) -> [Suggestion] {
        let allowed = Set(eligible.compactMap(productID(for:)))
        let products = Dictionary(data.products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var names: Set<String> = []
        return batch.recommendations.prefix(Self.maxRecommendations).compactMap { id in
            guard allowed.contains(id), let product = products[id], let quantity = quantities[id],
                  names.insert(GroceryCapture.normalize(product.name)).inserted else { return nil }
            let reason = (batch.reasons?[id]).flatMap { supportedReasons(for: id).contains($0) ? $0 : nil }
            let proposed = (batch.suggestedQuantities?[id]).flatMap {
                supportedQuantities(for: id).contains($0) ? $0 : nil
            }
            return Suggestion(product: product, quantity: proposed ?? quantity, reason: reason)
        }
    }
}

struct GroceryDecisionUsage {
    static let dailyLimit = 20
    private let key = "decisionSuccessfulBatchUsage"
    var defaults: UserDefaults

    func requireCapacity(at now: Date) throws {
        guard count(at: now) < Self.dailyLimit else { throw GroceryDecisionError.quota }
    }

    func recordSavedBatch(at now: Date) {
        defaults.set([day(at: now), count(at: now) + 1], forKey: key)
    }

    private func count(at now: Date) -> Int {
        guard let entry = defaults.array(forKey: key) as? [Int],
              entry.count == 2, entry[0] == day(at: now) else { return 0 }
        return entry[1]
    }

    private func day(at now: Date) -> Int {
        Int(floor(now.timeIntervalSince1970 / 86400))
    }
}

enum GroceryDecisionError: Error, LocalizedError {
    case invalidResponse, malformedResponse, refused, unauthorized, forbidden, credits, quota, rateLimited(TimeInterval?)
    case rejectedRequest, inputTooLarge, network, timeout, unavailable, temporarilyUnavailable(TimeInterval), keyStorage, invalidKey

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "התשובה מהספק לא תאמה את הבקשה."
        case .malformedResponse: return "לא הצלחנו לקרוא את התשובה מהספק."
        case .refused: return "הספק לא סיפק החלטה עבור הרשימה."
        case .unauthorized: return "הספק לא קיבל את מפתח ה־API. כדאי לבדוק שהוא פעיל ולעדכן אותו בהגדרות."
        case .forbidden: return "הספק חסם את הגישה. כדאי לבדוק את ההרשאות והגדרות החשבון אצל הספק."
        case .credits: return "הספק דחה את החיוב. כדאי לבדוק את היתרה ואת מגבלת התקציב של מפתח ה־API."
        case .quota: return "נוצלה מכסת עדכוני ההמלצות היומית של האפליקציה במכשיר הזה."
        case .rateLimited(let delay):
            if let delay, delay >= 60, delay <= 86400 {
                return "הספק הגביל את קצב הבקשות. אפשר לנסות שוב בעוד כ־\(Int(ceil(delay / 60))) דקות."
            }
            return "הספק הגביל את קצב הבקשות. אפשר לנסות שוב מאוחר יותר."
        case .rejectedRequest: return "הספק דחה את הבקשה. כדאי לבדוק את הגדרות הספק והמודל."
        case .inputTooLarge: return "היסטוריית הקניות גדולה מהמגבלה של הספק."
        case .network: return "החיבור לספק נקטע. כדאי לבדוק את האינטרנט ולרענן שוב."
        case .timeout: return "הספק לא ענה בזמן. אפשר לרענן שוב."
        case .unavailable, .temporarilyUnavailable: return "הספק אינו זמין כרגע. אפשר לנסות שוב מאוחר יותר."
        case .keyStorage: return "לא הצלחנו לעדכן את המפתח המאובטח במכשיר."
        case .invalidKey: return "יש להזין מפתח API תקין ללא רווחים."
        }
    }
}


/// Explicit choices scoped to a list. They remain evidence for future decisions.
struct GroceryAisleMemory: Codable, Hashable {
    enum Source: String, Codable { case reviewedSuggestion, manualMove }

    var productName: String
    var section: String
    var recordedAt: Date
    var source: Source
    var version = 1

    struct Entry: Codable, Hashable {
        let listID: UUID
        let productID: UUID
        let observation: GroceryAisleMemory

        var recordKey: String { "aisle_\(listID.uuidString)_\(productID.uuidString)" }
    }

    static func record(_ observations: [(UUID, Self)], listID: UUID, in data: inout ShoppingData) {
        guard data.lists.contains(where: { $0.id == listID }) else { return }
        for (productID, observation) in observations {
            let entry = Entry(listID: listID, productID: productID, observation: observation)
            if let index = data.aisleMemory.firstIndex(where: { $0.recordKey == entry.recordKey }) {
                if data.aisleMemory[index].observation.recordedAt <= observation.recordedAt {
                    data.aisleMemory[index] = entry
                }
            } else {
                data.aisleMemory.append(entry)
            }
        }
    }

    static func relevant(productIDs: Set<UUID>, listID: UUID, in data: ShoppingData, now: Date) -> [Self] {
        guard data.lists.contains(where: { $0.id == listID }) else { return [] }
        let memory = Dictionary(data.aisleMemory.lazy.filter { $0.listID == listID }
            .map { ($0.productID, $0.observation) }, uniquingKeysWith: { first, last in
                first.recordedAt >= last.recordedAt ? first : last
            })
        let sections = Set(data.sectionNames(in: listID))
        let cutoff = now.addingTimeInterval(-180 * 86400)
        return data.products.compactMap { product -> Self? in
            guard productIDs.contains(product.id), let observation = memory[product.id],
                  observation.version == 1, observation.productName == product.name,
                  observation.recordedAt >= cutoff, observation.recordedAt <= now,
                  sections.contains(observation.section) else { return nil }
            return observation
        }.sorted { ($0.recordedAt, $0.section) > ($1.recordedAt, $1.section) }
    }
}

struct GrocerySectionDecision: Hashable {
    let item: ShoppingItem
    let productName: String
    let section: String

    static func candidates(in data: ShoppingData, listID: UUID) -> [ShoppingItem] {
        data.items.filter {
            $0.listID == listID && $0.sectionName == nil && $0.manualOrder == nil
        }
    }

    static func apply(_ decisions: [Self], listID: UUID, to data: inout ShoppingData, now: Date = .now) -> Bool {
        let sections = Set(data.sectionNames(in: listID))
        let eligible = Set(candidates(in: data, listID: listID))
        guard !decisions.isEmpty, Set(decisions.map { $0.item.id }).count == decisions.count,
              decisions.allSatisfy({ decision in
                  eligible.contains(decision.item) && decision.section != "אחר"
                    && sections.contains(decision.section)
                    && data.products.contains {
                        $0.id == decision.item.productID && $0.name == decision.productName
                    }
              }) else { return false }
        let destinations = Dictionary(uniqueKeysWithValues: decisions.map { ($0.item.id, $0.section) })
        for index in data.items.indices {
            if let section = destinations[data.items[index].id] {
                data.items[index].sectionName = section
                data.items[index].needsVoiceAisle = nil
            }
        }
        GroceryAisleMemory.record(decisions.map {
            ($0.item.productID, GroceryAisleMemory(productName: $0.productName,
                section: $0.section, recordedAt: now, source: .reviewedSuggestion))
        }, listID: listID, in: &data)
        return true
    }
}


struct GroceryRouteDecision {
    let listID: UUID
    let current: [String]
    let proposed: [String]

    func apply(to data: inout ShoppingData) -> Bool {
        guard current != proposed, proposed.count == current.count, Set(proposed) == Set(current),
              let index = data.lists.firstIndex(where: { $0.id == listID }),
              data.sectionNames(in: listID).filter({ $0 != "אחר" }) == current
        else { return false }
        data.lists[index].sections = proposed
        return true
    }
}


/// A reviewed change to two active rows. Catalog and purchase IDs stay intact.
struct GroceryConsolidation: Hashable {
    enum Quantity: String {
        case keepFirst, keepSecond, add
    }

    let first: ShoppingItem
    let second: ShoppingItem
    let name: String
    let quantity: Quantity

    var merged: ShoppingItem? {
        let (sum, overflow) = first.quantity.addingReportingOverflow(second.quantity)
        var result = first
        switch quantity {
        case .keepFirst: break
        case .keepSecond: result.quantity = second.quantity
        case .add:
            guard !overflow else { return nil }
            result.quantity = sum
        }
        guard (1...9999).contains(result.quantity) else { return nil }
        return result
    }

    static func candidates(in data: ShoppingData, listID: UUID) -> [[ShoppingItem]] {
        let groups = ProductLearning.groups(in: data, listID: listID)
        let items = data.items.filter { $0.listID == listID }
        let grouped = Dictionary(grouping: items) { groups[$0.productID] ?? [$0.productID] }
        return grouped.values.compactMap { group in
            guard group.count == 2, compatible(group[0], group[1]) else { return nil }
            return group.sorted { ($0.addedAt, $0.id.uuidString) < ($1.addedAt, $1.id.uuidString) }
        }.sorted { ($0[0].addedAt, $0[0].id.uuidString) < ($1[0].addedAt, $1[0].id.uuidString) }
    }

    func apply(to data: inout ShoppingData) -> Bool {
        guard first.id != second.id, first.listID == second.listID,
              Self.compatible(first, second), let merged,
              let index = data.items.firstIndex(of: first), data.items.contains(second),
              data.products.contains(where: { $0.id == first.productID && $0.name == name }),
              Self.candidates(in: data, listID: first.listID).contains([first, second]),
              !data.purchases.contains(where: { $0.sourceItemID == first.id || $0.sourceItemID == second.id })
        else { return false }
        data.items[index] = merged
        data.items.removeAll { $0.id == second.id }
        return true
    }

    func undo(in data: inout ShoppingData) -> Bool {
        guard let merged, let index = data.items.firstIndex(of: merged),
              !data.items.contains(where: { $0.id == second.id }),
              !data.purchases.contains(where: { $0.sourceItemID == second.id || $0.sourceItemID == first.id })
        else { return false }
        data.items[index] = first
        data.items.append(second)
        return true
    }

    private static func plain(_ item: ShoppingItem) -> Bool {
        item.note == nil && item.photoFilename == nil && item.photoData == nil
            && item.clarification == nil && item.shoppingPlace == nil && item.unavailable != true
            && item.manualOrder == nil && !item.isUrgent && (1...9999).contains(item.quantity)
    }

    private static func compatible(_ first: ShoppingItem, _ second: ShoppingItem) -> Bool {
        plain(first) && plain(second) && first.unit == second.unit && first.sectionName == second.sectionName
    }
}
