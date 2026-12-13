import Foundation
import CryptoKit

/// A proposal is a projection of the shared batch. Only a human action creates
/// an item. Refreshes therefore cannot rewrite quantities, flags or ordering.
struct LivingProposal: Identifiable {
    let item: ShoppingItem
    let suggestion: Suggestion
    var id: UUID { item.id }

    static func identity(list: UUID, product: UUID, lastPurchase: UUID) -> UUID {
        let input = "\(list)/\(product)/\(lastPurchase)"
        let b = Array(SHA256.hash(data: Data(input.utf8)))
        return UUID(uuid: (b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],
                            b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]))
    }

    static func mayRefresh(lastPurchase: Date?, now: Date) -> Bool {
        guard let lastPurchase else { return true }
        return now.timeIntervalSince(lastPurchase) >= ShoppingSession.inactivityThreshold
    }
}

extension ShoppingData {
    func proposals(in list: UUID, now: Date = .now) -> [LivingProposal] {
        guard lists.contains(where: { $0.id == list && $0.decisionRecommendations == true }),
              let batch = decisionBatches.first(where: { $0.listID == list }),
              batch.historyRevision != nil, batch.generatedAt <= now,
              now.timeIntervalSince(batch.generatedAt) < 7 * 86400 else { return [] }
        let context = GroceryDecisionContext(data: self, listID: list, now: now, fullWindow: batch.forecast?.strategy == 3)
        let groups = ProductLearning.groups(in: self, listID: list)
        let positions = ShoppingRouteOrder.positions(from: purchases.filter { $0.listID == list })
        let rows: [LivingProposal] = context.suggestions(from: batch, in: self).compactMap { suggestion in
            let product = suggestion.id
            let aliases = groups[product] ?? [product]
            guard let last = purchases.filter({ $0.listID == list && aliases.contains($0.productID) })
                .max(by: { ($0.purchasedAt, $0.id.uuidString) < ($1.purchasedAt, $1.id.uuidString) }),
                last.purchasedAt < batch.generatedAt,
                !deferrals.contains(where: { $0.listID == list && aliases.contains($0.productID)
                    && ($0.recordedAt ?? .distantPast) >= batch.generatedAt }) else { return nil }
            let id = LivingProposal.identity(list: list, product: product, lastPurchase: last.id)
            guard !items.contains(where: { $0.id == id }), !purchases.contains(where: { $0.id == id }) else { return nil }
            var item = ShoppingItem(id: id, productID: product, quantity: suggestion.quantity,
                                    addedAt: batch.generatedAt, listID: list)
            item.unit = suggestion.product.preferredUnit
            item.sectionName = GroceryCapture.learnedSection(for: product, in: self, listID: list)
            return LivingProposal(item: item, suggestion: suggestion)
        }
        return rows.sorted { (positions[$0.item.productID] ?? 2) < (positions[$1.item.productID] ?? 2) }
    }
}

extension ShoppingData {
    // The batch may have rotated during an offline shopping trip. Validate
    // against the purchase cycle instead of requiring the old batch to exist.
    func offlineProposal(for command: WatchPurchaseCommand) -> ShoppingItem? {
        guard let product = command.proposedProduct, let quantity = command.proposedQuantity,
              (1...9999).contains(quantity), products.contains(where: { $0.id == product }) else { return nil }
        let list = command.listID
        let aliases = ProductLearning.groups(in: self, listID: list)[product] ?? [product]
        guard !items.contains(where: { $0.listID == list && aliases.contains($0.productID) }),
              !purchases.contains(where: { $0.id == command.itemID }),
              let last = purchases.filter({ $0.listID == list && aliases.contains($0.productID) })
                .max(by: { ($0.purchasedAt, $0.id.uuidString) < ($1.purchasedAt, $1.id.uuidString) }),
              LivingProposal.identity(list: list, product: product, lastPurchase: last.id) == command.itemID
        else { return nil }
        var item = ShoppingItem(id: command.itemID, productID: product, quantity: quantity,
                                addedAt: command.date, listID: list)
        item.unit = command.proposedUnit
        item.sectionName = GroceryCapture.learnedSection(for: product, in: self, listID: list)
        return item
    }
}
