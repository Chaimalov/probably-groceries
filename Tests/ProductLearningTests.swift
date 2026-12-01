import Foundation
import XCTest

final class ProductLearningTests: XCTestCase {
    private func fixture() -> (ShoppingData, UUID, UUID, Date) {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        var a = Product(id: UUID(), name: "ביצים", usualQuantity: 1)
        let b = Product(id: UUID(), name: "בייצים", usualQuantity: 1)
        a.learningLinks = [ProductLearningLink(listID: ShoppingList.defaultID, targetID: b.id,
            sourceName: a.name, targetName: b.name, sourceUnit: nil, targetUnit: nil,
            model: "mercury-decide", policyVersion: "product-identity-v1", probability: 0.995,
            confidence: 0.99, createdAt: now)]
        let purchases = [(a.id, 28.0), (b.id, 21.0), (a.id, 14.0)].map { id, days in
            Purchase(id: UUID(), productID: id, quantity: 1,
                purchasedAt: now.addingTimeInterval(-days * 86400), sourceItemID: UUID())
        }
        return (ShoppingData(products: [a, b], purchases: purchases), a.id, b.id, now)
    }

    func testApprovedIdentityIsReversibleAndPreservesPurchaseBytes() throws {
        var (data, a, b, now) = fixture()
        data.products[0].learningLinks = nil
        let listID = ShoppingList.defaultID
        let review = ProductLearning.Review(source: data.products[0], target: data.products[1],
            listID: listID, model: "test", now: now)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(data.purchases)

        var stale = data
        stale.products[1].name = "ביצי שוקולד"
        XCTAssertFalse(ProductLearning.apply(review, to: &stale))
        var otherList = data
        otherList.purchases[1].listID = UUID()
        XCTAssertFalse(ProductLearning.apply(review, to: &otherList))

        XCTAssertTrue(ProductLearning.apply(review, to: &data))
        XCTAssertFalse(ProductLearning.apply(review, to: &data))
        XCTAssertEqual(ProductLearning.groups(in: data, listID: listID)[a], Set([a, b]))
        XCTAssertEqual(try encoder.encode(data.purchases), before)

        let restored = try JSONDecoder().decode(ShoppingData.self, from: encoder.encode(data))
        data = restored
        XCTAssertTrue(ProductLearning.undo(review.link, sourceID: a, in: &data))
        XCTAssertFalse(ProductLearning.undo(review.link, sourceID: a, in: &data))
        XCTAssertEqual(ProductLearning.groups(in: data, listID: listID)[a], Set([a]))
        XCTAssertEqual(try encoder.encode(data.purchases), before)
    }

    func testCaptureReusesConfirmedAliasWithoutAddingToAnotherActiveRow() {
        var (data, canonical, alias, _) = fixture()
        let listID = ShoppingList.defaultID
        let scope: Set<UUID> = [canonical, alias]
        let first = data.insertItem(name: "בייצים", quantity: 1, category: nil, department: nil,
            urgent: false, listID: listID, productScope: scope)
        XCTAssertEqual(first?.productID, canonical)
        let second = data.insertItem(name: "בייצים", quantity: 2, category: nil, department: nil,
            urgent: false, listID: listID, productScope: scope)
        XCTAssertEqual(second?.productID, alias)
        XCTAssertEqual(data.items.map(\.quantity), [1, 2])
        XCTAssertEqual(data.products.count, 2)
    }

    func testLinkedNamesLearnFromCombinedHistoryAndYieldOneSuggestion() throws {
        let (data, a, _, now) = fixture()
        let restored = try JSONDecoder().decode(ShoppingData.self, from: JSONEncoder().encode(data))
        let context = GroceryDecisionContext(data: restored, listID: ShoppingList.defaultID, now: now)
        XCTAssertEqual(context.eligible.count, 1)
        XCTAssertEqual(context.productIDs, [a])
        XCTAssertEqual(context.state.products.first?.events.count, 3)
        XCTAssertEqual(restored.purchases.map(\.productID), data.purchases.map(\.productID))
        XCTAssertEqual(restored.products.map(\.name), ["ביצים", "בייצים"])
    }

    func testActiveAliasOrDeferredAliasSuppressesWholeGroup() {
        var (data, _, b, now) = fixture()
        data.items = [ShoppingItem(id: UUID(), productID: b, quantity: 1, addedAt: now)]
        XCTAssertTrue(GroceryDecisionContext(data: data, listID: ShoppingList.defaultID, now: now).eligible.isEmpty)
        data.items = []
        data.deferrals = [Deferral(productID: b, until: now.addingTimeInterval(86400))]
        XCTAssertTrue(GroceryDecisionContext(data: data, listID: ShoppingList.defaultID, now: now).eligible.isEmpty)
    }

    func testRenameUnitChangeOrDifferentListInvalidatesLink() {
        let (original, a, _, now) = fixture()
        var renamed = original
        renamed.products[1].name = "ביצי שוקולד"
        XCTAssertEqual(ProductLearning.groups(in: renamed, listID: ShoppingList.defaultID)[a]?.count, 1)
        var units = original
        units.products[1].preferredUnit = "חבילות"
        XCTAssertEqual(ProductLearning.groups(in: units, listID: ShoppingList.defaultID)[a]?.count, 1)
        XCTAssertEqual(ProductLearning.groups(in: original, listID: UUID())[a]?.count, 1)
        XCTAssertEqual(GroceryDecisionContext(data: renamed, listID: ShoppingList.defaultID, now: now).eligible.count, 2)
    }

    func testCyclesTerminateAndWeakLinksAreIgnored() {
        var (data, a, b, _) = fixture()
        var reverse = data.products[0].learningLinks![0]
        reverse.targetID = a; reverse.sourceName = "בייצים"; reverse.targetName = "ביצים"
        data.products[1].learningLinks = [reverse]
        XCTAssertEqual(ProductLearning.groups(in: data, listID: ShoppingList.defaultID)[b]?.count, 2)
        data.products[0].learningLinks?[0].probability = 0.5
        data.products[1].learningLinks?[0].confidence = 0.5
        XCTAssertEqual(ProductLearning.groups(in: data, listID: ShoppingList.defaultID)[a]?.count, 1)
    }
}
