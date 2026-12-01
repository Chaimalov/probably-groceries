import Foundation

struct ProductLearningLink: Codable, Hashable {
    var listID: UUID
    var targetID: UUID
    var sourceName: String
    var targetName: String
    var sourceUnit: String?
    var targetUnit: String?
    var model: String
    var policyVersion: String
    var probability: Double
    var confidence: Double
    var createdAt: Date
}

enum ProductLearning {
    static let reviewedPolicy = "product-identity-reviewed-v1"

    struct Review: Hashable {
        let sourceID: UUID
        let link: ProductLearningLink

        init(source: Product, target: Product, listID: UUID, model: String, now: Date) {
            sourceID = source.id
            link = ProductLearningLink(listID: listID, targetID: target.id,
                sourceName: source.name, targetName: target.name,
                sourceUnit: source.preferredUnit, targetUnit: target.preferredUnit,
                model: model, policyVersion: ProductLearning.reviewedPolicy,
                probability: 0, confidence: 0, createdAt: now)
        }
    }

    static func apply(_ review: Review, to data: inout ShoppingData) -> Bool {
        let link = review.link
        let scoped = observedIDs(in: data, listID: link.listID)
        guard data.lists.contains(where: { $0.id == link.listID }),
              review.sourceID != link.targetID,
              scoped.contains(review.sourceID), scoped.contains(link.targetID),
              !data.lists.contains(where: { list in
                  guard list.id != link.listID else { return false }
                  let other = observedIDs(in: data, listID: list.id)
                  return other.contains(review.sourceID) || other.contains(link.targetID)
                      || data.deferrals.contains {
                          $0.listID == list.id && ($0.productID == review.sourceID || $0.productID == link.targetID)
                      }
              }),
              let index = data.products.firstIndex(where: { $0.id == review.sourceID }),
              let target = data.products.first(where: { $0.id == link.targetID }),
              link.policyVersion == reviewedPolicy,
              valid(link, source: data.products[index], target: target),
              groups(in: data, listID: link.listID)[review.sourceID]?.contains(link.targetID) == false
        else { return false }
        // An older proposal for this endpoint must not overwrite a newer review.
        var links = data.products[index].learningLinks ?? []
        guard !links.contains(where: {
            $0.listID == link.listID && $0.targetID == link.targetID && $0.createdAt >= link.createdAt
        }) else { return false }
        links.removeAll { $0.listID == link.listID && $0.targetID == link.targetID }
        links.append(link)
        data.products[index].learningLinks = links
        return true
    }

    static func undo(_ link: ProductLearningLink, sourceID: UUID, in data: inout ShoppingData) -> Bool {
        guard link.policyVersion == reviewedPolicy, data.lists.contains(where: { $0.id == link.listID }),
              let index = data.products.firstIndex(where: { $0.id == sourceID }),
              var links = data.products[index].learningLinks,
              let linkIndex = links.firstIndex(of: link) else { return false }
        links.remove(at: linkIndex)
        data.products[index].learningLinks = links.isEmpty ? nil : links
        return true
    }

    private static func observedIDs(in data: ShoppingData, listID: UUID) -> Set<UUID> {
        Set(data.items.filter { $0.listID == listID }.map(\.productID)
            + data.purchases.filter { $0.listID == listID }.map(\.productID))
    }

    private static func valid(_ link: ProductLearningLink, source: Product, target: Product) -> Bool {
        guard source.name == link.sourceName, target.name == link.targetName,
              source.preferredUnit == link.sourceUnit, target.preferredUnit == link.targetUnit else { return false }
        if link.policyVersion == reviewedPolicy {
            return link.sourceUnit == link.targetUnit
        }
        return link.sourceUnit == link.targetUnit && link.policyVersion == "product-identity-v1"
            && link.probability >= 0.98 && link.confidence >= 0.9
    }

    static func candidates(for source: Product, in data: ShoppingData, listID: UUID) -> [Product] {
        let scoped = observedIDs(in: data, listID: listID)
        let left = normalized(source.name)
        let words = Set(left.split(separator: " "))
        var scored: [(product: Product, distance: Double)] = []
        for candidate in data.products where candidate.id != source.id && scoped.contains(candidate.id) {
            let right = normalized(candidate.name)
            let length = max(1, max(left.count, right.count))
            let distance = Double(editDistance(left, right)) / Double(length)
            let overlaps = !words.isDisjoint(with: Set(right.split(separator: " ")))
            let score = overlaps ? min(distance, 0.5) : distance
            if score <= 0.55 { scored.append((candidate, score)) }
        }
        scored.sort { left, right in
            if left.distance == right.distance { return left.product.id.uuidString < right.product.id.uuidString }
            return left.distance < right.distance
        }
        return scored.prefix(8).map { $0.product }
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "he_IL"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func editDistance(_ left: String, _ right: String) -> Int {
        let a = Array(left.prefix(120)), b = Array(right.prefix(120))
        var previous = Array(0...b.count)
        for (i, character) in a.enumerated() {
            var row = [i + 1]
            for (j, other) in b.enumerated() {
                row.append(min(row[j] + 1, previous[j + 1] + 1, previous[j] + (character == other ? 0 : 1)))
            }
            previous = row
        }
        return previous[b.count]
    }

    static func groups(in data: ShoppingData, listID: UUID) -> [UUID: Set<UUID>] {
        let products = Dictionary(data.products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let scoped = Set(data.items.filter { $0.listID == listID }.map(\.productID)
            + data.purchases.filter { $0.listID == listID }.map(\.productID)
            + data.deferrals.filter { $0.listID == listID }.map(\.productID))
        var adjacency: [UUID: Set<UUID>] = [:]
        for source in data.products where scoped.contains(source.id) {
            for link in source.learningLinks ?? [] where link.listID == listID {
                guard scoped.contains(link.targetID), let target = products[link.targetID],
                      valid(link, source: source, target: target) else { continue }
                adjacency[source.id, default: []].insert(target.id)
                adjacency[target.id, default: []].insert(source.id)
            }
        }
        var result: [UUID: Set<UUID>] = [:]
        for id in products.keys where result[id] == nil {
            var group: Set<UUID> = [], pending = [id]
            while let next = pending.popLast() {
                guard group.insert(next).inserted else { continue }
                pending.append(contentsOf: adjacency[next] ?? [])
            }
            for member in group { result[member] = group }
        }
        return result
    }

    static func representative(of ids: Set<UUID>, in data: ShoppingData, listID: UUID, now: Date = .now) -> UUID? {
        // Keep the name used in the latest purchase, with stable tie-breaking.
        data.purchases.filter { $0.listID == listID && ids.contains($0.productID) && $0.purchasedAt <= now }
            .sorted { $0.purchasedAt == $1.purchasedAt ? $0.id.uuidString < $1.id.uuidString : $0.purchasedAt > $1.purchasedAt }
            .first?.productID ?? ids.sorted { $0.uuidString < $1.uuidString }.first
    }
}
