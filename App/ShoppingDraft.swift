import Foundation

struct DraftEntry: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var productID: UUID?
    var originalName: String? = nil
    var name: String
    var quantity: Int
    var unit: String?
    var place: String?
    var included = true
    var note: String? = nil
    var photoData: Data? = nil
    var section: String? = nil
    var reason: String?
    // Optional for drafts written before per-request timestamps existed.
    var requestedAt: Date? = nil
    var isDecisionSuggestion: Bool? = nil
}

struct ShoppingDraft: Codable, Equatable {
    var token = UUID()
    var listID: UUID
    var createdAt = Date.now
    var entries: [DraftEntry]
    var unfinishedName: String? = nil

    // Only additions are stored. Retained requests always come from the live
    // list, so confirmation cannot resurrect a stale purchase or deletion.
    func additions(to data: ShoppingData) -> [DraftEntry] {
        let active = Set(data.items.filter { $0.listID == listID }.map(\.productID))
        let purchasedSinceDraft = Set(data.purchases.filter { $0.listID == listID && $0.purchasedAt >= createdAt }.map(\.productID))
        let removedSinceDraft = Set(data.deferrals.filter { $0.listID == listID && ($0.recordedAt ?? .distantPast) >= createdAt }.map(\.productID))
        return entries.filter {
            $0.included && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            ($0.productID.map { !active.contains($0) && !purchasedSinceDraft.contains($0) && !removedSinceDraft.contains($0) } ?? true)
        }
    }
}

extension ShoppingDraft {
    func applying(to current: ShoppingData, productScope: Set<UUID>) -> ShoppingData {
        guard current.lists.contains(where: { $0.id == listID }), !current.confirmedDrafts.contains(token) else { return current }
        var updated = current
        for entry in additions(to: current) {
            let requestTime = entry.requestedAt ?? createdAt
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let productID: UUID
            if let id = entry.productID {
                guard productScope.contains(id), let index = updated.products.firstIndex(where: { $0.id == id }) else { continue }
                productID = id
                // Preserve a newer explicit rename arriving during preparation.
                if updated.products[index].name == entry.originalName,
                   !updated.products.contains(where: { $0.id != id && productScope.contains($0.id) && Self.normalize($0.name) == Self.normalize(name) }) {
                    updated.products[index].name = name
                }
            } else {
                let batchIDs = Set(updated.items.filter { $0.listID == listID }.map(\.productID))
                if let existing = updated.products.first(where: {
                    (productScope.contains($0.id) || batchIDs.contains($0.id)) && Self.normalize($0.name) == Self.normalize(name)
                }) { productID = existing.id }
                else {
                    productID = entry.id
                    updated.products.append(Product(id: productID, name: name, usualQuantity: entry.quantity))
                }
            }
            guard !updated.items.contains(where: { $0.listID == listID && $0.productID == productID }),
                  !updated.deferrals.contains(where: { $0.listID == listID && $0.productID == productID && ($0.recordedAt ?? .distantPast) >= requestTime }),
                  !updated.purchases.contains(where: { $0.listID == listID && $0.productID == productID && $0.purchasedAt >= requestTime }) else { continue }
            let proposal = updated.proposals(in: listID).first { $0.item.productID == productID }
            var item = ShoppingItem(id: proposal?.id ?? entry.id, productID: productID, quantity: max(1, min(9999, entry.quantity)), addedAt: .now, listID: listID)
            item.note = entry.note
            item.unit = entry.unit
            item.shoppingPlace = entry.place?.trimmingCharacters(in: .whitespacesAndNewlines)
            if item.shoppingPlace == "" { item.shoppingPlace = nil }
            item.photoData = entry.photoData
            item.sectionName = entry.section
            updated.items.append(item)
        }
        updated.confirmedDrafts.append(token)
        return updated
    }
    private static func normalize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

enum ShoppingInputParser {
    struct Result: Equatable { var name: String; var quantity: Int; var unit: String? }
    static func parse(_ raw: String) -> Result {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if parts.count >= 3 {
            if let unit = unit(for: parts[1]), let quantity = number(parts[0]) {
                return Result(name: parts.dropFirst(2).joined(separator: " "), quantity: quantity, unit: unit)
            }
            if let unit = unit(for: parts[parts.count - 1]), let quantity = number(parts[parts.count - 2]) {
                return Result(name: parts.dropLast(2).joined(separator: " "), quantity: quantity, unit: unit)
            }
        }
        return Result(name: text, quantity: 1, unit: nil)
    }
    static func parseDictation(_ raw: String) -> Result {
        let parsed = parse(raw)
        guard parsed.unit == nil else { return parsed }
        let words = parsed.name.split(whereSeparator: \.isWhitespace)
        guard words.count >= 2,
              let quantity = number(String(words[0])),
              let noun = countedProducts[String(words[1])] else { return parsed }
        // Normalize only known product nouns, preserving any variety or brand.
        let name = ([noun] + words.dropFirst(2).map(String.init)).joined(separator: " ")
        return Result(name: name, quantity: quantity, unit: nil)
    }

    private static let countedProducts = [
        "גמבה": "גמבה", "גמבות": "גמבה", "פלפל": "פלפל", "פלפלים": "פלפל",
        "עגבנייה": "עגבנייה", "עגבניה": "עגבנייה", "עגבניות": "עגבנייה",
        "מלפפון": "מלפפון", "מלפפונים": "מלפפון", "גזר": "גזר", "גזרים": "גזר",
        "בצל": "בצל", "בצלים": "בצל", "אבוקדו": "אבוקדו", "אבוקדואים": "אבוקדו",
        "בננה": "בננה", "בננות": "בננה", "תפוח": "תפוח", "תפוחים": "תפוח",
        "לימון": "לימון", "לימונים": "לימון", "תפוז": "תפוז", "תפוזים": "תפוז",
        "ביצה": "ביצה", "ביצים": "ביצה", "חלה": "חלה", "חלות": "חלה",
        "פיתה": "פיתה", "פיתות": "פיתה", "לחמנייה": "לחמנייה", "לחמניות": "לחמנייה"
    ]

    static func unit(for text: String) -> String? {
        units[text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    private static func number(_ word: String) -> Int? {
        guard let value = Int(word) ?? numbers[word.lowercased()], (1...9999).contains(value) else { return nil }
        return value
    }

    private static let units = [
        "pack": "packs", "packs": "packs", "liter": "liters", "liters": "liters", "kg": "kg",
        "חב": "חבילות", "חב׳": "חבילות", "חבילה": "חבילות", "חבילות": "חבילות",
        "ליטר": "ליטרים", "ליטרים": "ליטרים", "קילו": "ק״ג", "קילוגרם": "ק״ג", "ק״ג": "ק״ג",
        "יח׳": "יחידות", "יח'": "יחידות", "יח": "יחידות", "יחידה": "יחידות", "יחידות": "יחידות",
        "בקבוק": "בקבוקים", "בקבוקים": "בקבוקים"
    ]
    private static let numbers = [
        "אחת": 1, "אחד": 1, "שתי": 2, "שני": 2, "שתיים": 2, "שניים": 2,
        "שלוש": 3, "שלושה": 3, "ארבע": 4, "ארבעה": 4, "חמש": 5, "חמישה": 5,
        "שש": 6, "שישה": 6, "שבע": 7, "שבעה": 7, "שמונה": 8,
        "תשע": 9, "תשעה": 9, "עשר": 10, "עשרה": 10,
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5
    ]

}



extension ShoppingDraft {
    // Editing a proposal is an explicit user request; preserve it even if the
    // provider later expires, disconnects or the device goes offline.
    func preservingExplicitDecisionEdits(comparedTo previous: ShoppingDraft) -> ShoppingDraft {
        var result = self
        for index in result.entries.indices where result.entries[index].isDecisionSuggestion == true {
            let current = result.entries[index]
            guard let old = previous.entries.first(where: { $0.id == current.id }) else { continue }
            if current.name != old.name || current.quantity != old.quantity || current.unit != old.unit ||
                current.place != old.place || current.note != old.note || current.photoData != old.photoData ||
                current.section != old.section || (!old.included && current.included) {
                result.entries[index].isDecisionSuggestion = nil
                result.entries[index].reason = nil
            }
        }
        return result
    }
}
