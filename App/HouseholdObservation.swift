import Foundation

/// Device-local change log. No snapshots of names, notes, accounts or photos.
/// Reconciliation observes arrival time separately from an event's effective date.
struct HouseholdObservation: Codable, Equatable {
    enum Action: String, Codable {
        case added, adopted, amountChanged, removed, purchased, corrected, reversed
        case placed, dismissed, expired, withdrawn, dismissalReversed
    }
    enum Source: String, Codable { case app, watch, siri, sync, system }
    var id = UUID()
    var version = 1
    let list: UUID
    let product: UUID
    let row: UUID?
    let action: Action
    let source: Source
    let occurred: Date
    let available: Date
    let quantity: Int?
    let unit: String?

    static func changes(from old: ShoppingData, to new: ShoppingData, at now: Date,
                        source: Source) -> [Self] {
        var result = [Self]()
        let valid = Set(new.lists.map(\.id))
        func append(_ action: Action, _ list: UUID, _ product: UUID, _ row: UUID?,
                    _ date: Date, _ quantity: Int? = nil, _ unit: String? = nil) {
            guard valid.contains(list) else { return }
            result.append(Self(list: list, product: product, row: row, action: action,
                source: source, occurred: date, available: now, quantity: quantity, unit: unit))
        }
        let before = Dictionary(old.purchases.map { ($0.id,$0) }, uniquingKeysWith: { a,_ in a })
        let after = Set(new.purchases.map(\.id))
        let prior = Dictionary(old.items.map { ($0.id,$0) }, uniquingKeysWith: { a,_ in a })
        let current = Set(new.items.map(\.id))
        let lists = Set(new.decisionBatches.map(\.listID))
        var cycles = [UUID:LivingProposal]()
        let priorPlacements = Set(old.observations.lazy.filter { $0.action == .placed }.compactMap(\.row))
        if new.decisionBatches != old.decisionBatches {
            for batch in old.decisionBatches where valid.contains(batch.listID) {
                for row in old.proposals(in: batch.listID, now: min(now,batch.generatedAt.addingTimeInterval(7*86400-1))) {
                    cycles[row.id] = row
                }
            }
        }
        for item in new.items {
            if let previous = prior[item.id] {
                if previous.quantity != item.quantity || previous.unit != item.unit {
                    append(.amountChanged,item.listID,item.productID,item.id,now,item.quantity,item.unit)
                }
            } else if before[item.id] == nil {
                append(priorPlacements.contains(item.id) ? .adopted : .added,item.listID,item.productID,
                       item.id,item.addedAt,item.quantity,item.unit)
            }
        }
        for item in old.items where !current.contains(item.id) && !after.contains(item.id) {
            append(.removed,item.listID,item.productID,item.id,now)
        }
        for p in new.purchases {
            if let previous = before[p.id] {
                if previous.quantity != p.quantity || previous.unit != p.unit ||
                    previous.purchasedAt != p.purchasedAt || previous.productID != p.productID {
                    append(.corrected,p.listID,p.productID,p.id,now,p.quantity,p.unit)
                }
            } else {
                if prior[p.sourceItemID] == nil && priorPlacements.contains(p.sourceItemID) {
                    append(.adopted,p.listID,p.productID,p.sourceItemID,p.purchasedAt,p.quantity,p.unit)
                }
                append(.purchased,p.listID,p.productID,p.id,p.purchasedAt,p.quantity,p.unit)
            }
        }
        for p in old.purchases where !after.contains(p.id) { append(.reversed,p.listID,p.productID,p.id,now) }
        for d in new.deferrals where d.origin != nil && d.origin != .manual && !old.deferrals.contains(d) {
            append(.dismissed,d.listID,d.productID,nil,d.recordedAt ?? now)
        }
        for d in old.deferrals where d.origin != nil && d.origin != .manual && !new.deferrals.contains(d) {
            append(.dismissalReversed,d.listID,d.productID,nil,now)
        }
        if old.decisionBatches != new.decisionBatches {
            var remaining = Set<UUID>()
            for list in lists {
                for proposal in new.proposals(in: list, now: now) {
                    remaining.insert(proposal.id)
                    let row = proposal.item
                    if cycles[row.id] == nil {
                        append(.placed,list,row.productID,row.id,now,row.quantity,row.unit)
                    }
                }
            }
            for proposal in cycles.values where !remaining.contains(proposal.id) {
                let row = proposal.item
                let expiry = row.addedAt.addingTimeInterval(7*86400)
                append(expiry <= now ? .expired : .withdrawn,row.listID,row.productID,row.id,min(now,expiry))
            }
        }
        return result
    }
}

extension ShoppingData {
    mutating func observe(from old: ShoppingData, at now: Date, source: HouseholdObservation.Source) {
        let delta = HouseholdObservation.changes(from: old, to: self, at: now, source: source)
        let scopes = Set(lists.map(\.id))
        let cutoff = now.addingTimeInterval(-180*86400)
        let retained = observations.filter { scopes.contains($0.list) && $0.available >= cutoff }
        observations = Array((retained + delta).suffix(1024))
    }
}

extension HouseholdObservation {
    struct Outcomes: Codable, Equatable {
        var manualAdds = 0
        var quantityEdits = 0
        var placements = 0
        var adopted = 0
        var purchasesFromPlacements = 0
        var dismissed = 0
        var expired = 0
        var resurfaced = 0
        var leadHours = [Int]()
    }

    /// Place-based episodes, never impressions. An undo removes purchase credit.
    static func outcomes(_ observations: [Self], asOf: Date) -> Outcomes {
        var result = Outcomes()
        var starts = [UUID:Date]()
        var purchases = [UUID:Int]()
        var adopted = Set<UUID>()
        var active = [UUID:UUID]()
        var dismissed = Set<UUID>()
        for event in observations where event.available <= asOf && event.occurred <= asOf {
            if event.action == .dismissed {
                if active.removeValue(forKey: event.product) != nil {
                    result.dismissed += 1
                    dismissed.insert(event.product)
                }
            }
            guard let id = event.row else { continue }
            switch event.action {
            case .added:
                if event.source == .app || event.source == .siri { result.manualAdds += 1 }
            case .amountChanged: result.quantityEdits += 1
            case .placed:
                if active[event.product] != id {
                    result.placements += 1
                    if dismissed.remove(event.product) != nil { result.resurfaced += 1 }
                    active[event.product] = id
                    starts[id] = event.available
                }
            case .adopted:
                if starts[id] != nil { adopted.insert(id) }
            case .purchased:
                active[event.product] = nil
                if let start = starts[id], start <= event.occurred {
                    purchases[id] = Int(event.occurred.timeIntervalSince(start)/3600)
                }
            case .reversed: purchases[id] = nil
            case .expired, .withdrawn:
                if active[event.product] == id {
                    active[event.product] = nil
                    if event.action == .expired { result.expired += 1 }
                }
            default: break
            }
        }
        result.adopted = adopted.count
        result.purchasesFromPlacements = purchases.count
        result.leadHours = purchases.values.sorted()
        return result
    }
}
