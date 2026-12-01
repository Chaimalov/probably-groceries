import XCTest

final class SharedListBindingTests: XCTestCase {
    func testOnlySelectedListsProductsAndEventsEnterShare() {
        let sharedID = UUID(), privateID = UUID()
        let sharedProduct = Product(id: UUID(), name: "חלב", usualQuantity: 1)
        let privateProduct = Product(id: UUID(), name: "פרטי", usualQuantity: 1)
        let sharedItem = ShoppingItem(id: UUID(), productID: sharedProduct.id, quantity: 1,
                                      addedAt: .now, listID: sharedID)
        let privateItem = ShoppingItem(id: UUID(), productID: privateProduct.id, quantity: 1,
                                       addedAt: .now, listID: privateID)
        let data = ShoppingData(lists: [ShoppingList(id: sharedID, name: "ביחד"),
                                        ShoppingList(id: privateID, name: "פרטי")],
                                products: [sharedProduct, privateProduct], items: [sharedItem, privateItem])
        let keys = SharedListBinding.keys(in: data, listID: sharedID)
        XCTAssertTrue(keys.contains("product_\(sharedProduct.id.uuidString)"))
        XCTAssertTrue(keys.contains("item_\(sharedItem.id.uuidString)"))
        XCTAssertFalse(keys.contains("product_\(privateProduct.id.uuidString)"))
        XCTAssertFalse(keys.contains("item_\(privateItem.id.uuidString)"))
        XCTAssertFalse(keys.contains("list_\(privateID.uuidString)"))
    }

    func testReviewedIdentityAndUndoSyncAlongsidePartnerCheckOff() throws {
        let listID = UUID()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let source = Product(id: UUID(), name: "פטרוזליה", usualQuantity: 1)
        let target = Product(id: UUID(), name: "פטרוזיליה", usualQuantity: 1)
        let item = ShoppingItem(id: UUID(), productID: source.id, quantity: 2, addedAt: start, listID: listID)
        let previous = Purchase(id: UUID(), productID: target.id, quantity: 1,
            purchasedAt: start, sourceItemID: UUID(), listID: listID)
        let initial = ShoppingData(lists: [ShoppingList(id: listID, name: "ביחד")],
            products: [source, target], items: [item], purchases: [previous])
        var owner = SyncJournal(), participant = SyncJournal()
        owner.seed(initial, at: start)
        participant.seed(initial, at: start)
        var ownerData = initial, participantData = initial

        let review = ProductLearning.Review(source: source, target: target,
            listID: listID, model: "test", now: start.addingTimeInterval(1))
        XCTAssertTrue(ProductLearning.apply(review, to: &ownerData))
        owner.recordChanges(from: initial, to: ownerData, at: start.addingTimeInterval(1))
        let productKey = "product_\(source.id.uuidString)"
        let approval = try XCTUnwrap(owner.revisions[productKey])
        XCTAssertTrue(SharedListBinding.keys(in: ownerData, listID: listID).contains(productKey))

        var bought = Purchase(id: UUID(), productID: source.id, quantity: item.quantity,
            purchasedAt: start.addingTimeInterval(2), sourceItemID: item.id, listID: listID)
        bought.unit = "חבילות"
        participantData.items.removeAll()
        participantData.purchases.append(bought)
        participant.recordChanges(from: initial, to: participantData, at: bought.purchasedAt)
        for revision in participant.revisions.values { _ = owner.merge(revision, into: &ownerData) }
        for revision in owner.revisions.values { _ = participant.merge(revision, into: &participantData) }
        XCTAssertEqual(ProductLearning.groups(in: participantData, listID: listID)[source.id],
            Set([source.id, target.id]))
        XCTAssertEqual(Set(ownerData.purchases), Set([previous, bought]))
        XCTAssertEqual(Set(participantData.purchases), Set([previous, bought]))
        XCTAssertTrue(ownerData.items.isEmpty)

        let beforeUndo = participantData
        XCTAssertTrue(ProductLearning.undo(review.link, sourceID: source.id, in: &participantData))
        participant.recordChanges(from: beforeUndo, to: participantData, at: start.addingTimeInterval(3))
        let undo = try XCTUnwrap(participant.revisions[productKey])
        _ = owner.merge(undo, into: &ownerData)
        _ = owner.merge(approval, into: &ownerData)
        XCTAssertEqual(ProductLearning.groups(in: ownerData, listID: listID)[source.id], Set([source.id]))
        XCTAssertEqual(ownerData.products.first { $0.id == source.id },
            participantData.products.first { $0.id == source.id })
        XCTAssertEqual(Set(ownerData.purchases), Set([previous, bought]))
    }

    func testApprovedAisleEvidenceSyncsAndStaysScopedToItsList() throws {
        let listID = UUID(), otherID = UUID()
        let product = Product(id: UUID(), name: "חסה", usualQuantity: 1)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let row = ShoppingItem(id: UUID(), productID: product.id, quantity: 1, addedAt: now, listID: listID)
        let before = ShoppingData(lists: [
            ShoppingList(id: listID, name: "ביחד", sections: ["ירקות"]),
            ShoppingList(id: otherID, name: "פרטי", sections: ["ירקות"])
        ], products: [product], items: [row])
        var source = before
        let decision = GrocerySectionDecision(item: row, productName: product.name, section: "ירקות")
        XCTAssertTrue(GrocerySectionDecision.apply([decision], listID: listID, to: &source, now: now))
        var sending = SyncJournal(), receiving = SyncJournal(), replica = before
        sending.recordChanges(from: before, to: source, at: now)
        let key = "aisle_\(listID.uuidString)_\(product.id.uuidString)"
        XCTAssertNil(sending.revisions["list_\(listID.uuidString)"])
        let revision = try XCTUnwrap(sending.revisions[key])
        XCTAssertTrue(SharedListBinding.keys(in: source, listID: listID).contains(key))
        XCTAssertFalse(SharedListBinding.keys(in: source, listID: otherID).contains(key))
        XCTAssertTrue(receiving.merge(revision, into: &replica))
        let remembered = GroceryAisleMemory.relevant(productIDs: [product.id], listID: listID, in: replica, now: now)
        XCTAssertEqual(remembered.map(\.source), [.reviewedSuggestion])
        XCTAssertEqual(remembered.map(\.section), ["ירקות"])
        XCTAssertTrue(GroceryAisleMemory.relevant(productIDs: [product.id], listID: otherID, in: replica, now: now).isEmpty)
        replica.products[0].name = "חסה קפואה"
        XCTAssertTrue(GroceryAisleMemory.relevant(productIDs: [product.id], listID: listID, in: replica, now: now).isEmpty)
    }

    func testConcurrentAisleChoicesForDifferentProductsSurviveSync() {
        let listID = ShoppingList.defaultID
        let first = Product(id: UUID(), name: "חסה", usualQuantity: 1)
        let second = Product(id: UUID(), name: "לחם", usualQuantity: 1)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let list = ShoppingList(id: listID, name: "קניות", sections: ["ירקות", "מאפייה"])
        let initial = ShoppingData(lists: [list], products: [first, second])
        var ownerData = initial, partnerData = initial
        var owner = SyncJournal(), partner = SyncJournal()
        GroceryAisleMemory.record([(first.id, GroceryAisleMemory(productName: first.name,
            section: "ירקות", recordedAt: now, source: .manualMove))], listID: listID, in: &ownerData)
        GroceryAisleMemory.record([(second.id, GroceryAisleMemory(productName: second.name,
            section: "מאפייה", recordedAt: now, source: .reviewedSuggestion))], listID: listID, in: &partnerData)
        partnerData.lists[0].sections.reverse()
        owner.recordChanges(from: initial, to: ownerData, at: now)
        partner.recordChanges(from: initial, to: partnerData, at: now)
        for revision in partner.revisions.values { _ = owner.merge(revision, into: &ownerData) }
        for revision in owner.revisions.values { _ = partner.merge(revision, into: &partnerData) }
        XCTAssertEqual(Set(ownerData.aisleMemory), Set(partnerData.aisleMemory))
        XCTAssertEqual(ownerData.aisleMemory.count, 2)
        XCTAssertEqual(ownerData.lists[0].sections, ["מאפייה", "ירקות"])
    }

    func testDeletedRecordsKeepSharedRoutingAcrossRestart() throws {
        let listID = UUID()
        let item = ShoppingItem(id: UUID(), productID: UUID(), quantity: 1, addedAt: .now, listID: listID)
        var binding = SharedListBinding(listID: listID, zoneName: SharedListBinding.zoneName(for: listID),
                                        ownerName: "owner", isOwner: false)
        binding.includeRecords(in: ShoppingData(items: [item]))
        binding.includeRecords(in: ShoppingData())
        let restored = try JSONDecoder().decode(SharedListBinding.self, from: JSONEncoder().encode(binding))
        XCTAssertTrue(restored.keys.contains("item_\(item.id.uuidString)"))
        XCTAssertFalse(restored.isOwner)
        XCTAssertEqual(restored.ownerName, "owner")
    }

    func testOldJournalStillDecodes() throws {
        let json = Data(#"{"revisions":{},"zoneReady":true}"#.utf8)
        let journal = try JSONDecoder().decode(SyncJournal.self, from: json)
        XCTAssertNil(journal.sharedLists)
        XCTAssertTrue(journal.zoneReady)
    }

    func testConcurrentCheckOffAndUndoConvergeToOnePurchase() {
        let listID = UUID(), productID = UUID(), itemID = UUID()
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let item = ShoppingItem(id: itemID, productID: productID, quantity: 1, addedAt: time, listID: listID)
        let initial = ShoppingData(items: [item])
        let one = Purchase(id: itemID, productID: productID, quantity: 1,
                           purchasedAt: time.addingTimeInterval(10), sourceItemID: itemID, listID: listID)
        var two = one
        two.purchasedAt = time.addingTimeInterval(11)
        var owner = SyncJournal(), participant = SyncJournal()
        owner.seed(initial, at: time); participant.seed(initial, at: time)
        let first = ShoppingData(purchases: [one]), second = ShoppingData(purchases: [two])
        owner.recordChanges(from: initial, to: first, at: one.purchasedAt)
        participant.recordChanges(from: initial, to: second, at: two.purchasedAt)
        var ownerData = first, participantData = second
        for revision in participant.revisions.values { _ = owner.merge(revision, into: &ownerData) }
        for revision in owner.revisions.values { _ = participant.merge(revision, into: &participantData) }
        XCTAssertEqual(ownerData.purchases.count, 1)
        XCTAssertEqual(ownerData.purchases, participantData.purchases)
        participant.recordChanges(from: participantData, to: initial, at: time.addingTimeInterval(20))
        for revision in participant.revisions.values { _ = owner.merge(revision, into: &ownerData) }
        XCTAssertTrue(ownerData.purchases.isEmpty)
        XCTAssertEqual(ownerData.items.map(\.id), [itemID])
    }
}
