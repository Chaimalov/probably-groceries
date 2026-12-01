import Foundation
import XCTest

final class PredictionDiagnosticsTests: XCTestCase {
    func testExportPreservesEvidenceAndOmitsUnrelatedPersonalData() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let product = Product(id: UUID(), name: "חלב", usualQuantity: 2)
        var item = ShoppingItem(id: UUID(), productID: product.id, quantity: 2, addedAt: now)
        item.note = "private-note"
        item.photoData = Data("private-photo".utf8)
        item.photoFilename = "private-path"
        item.shoppingPlace = "private-place"
        let purchases = [21, 14, 7].map { days -> Purchase in
            var purchase = Purchase(id: UUID(), productID: product.id, quantity: 2,
                purchasedAt: now.addingTimeInterval(-Double(days) * 86400), sourceItemID: UUID())
            purchase.actorID = "private-account"
            purchase.note = item.note
            purchase.photoData = item.photoData
            return purchase
        }
        var data = ShoppingData(products: [product], items: [item], purchases: purchases)
        data.watchReceipts = [UUID()]
        data.confirmedDrafts = [UUID()]
        let report = PredictionDiagnostics(data: data, selectedListID: ShoppingList.defaultID, now: now)
        let bytes = try report.encoded()
        let text = try XCTUnwrap(String(data: bytes, encoding: .utf8))
        for secret in ["private-note", "private-photo", "private-path", "private-place", "private-account"] {
            XCTAssertFalse(text.contains(secret))
        }
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let replay = try decoder.decode(ShoppingData.self,
            from: JSONSerialization.data(withJSONObject: try XCTUnwrap(root["shoppingData"])))
        XCTAssertEqual(replay.purchases.count, 3)
        XCTAssertNil(replay.items.first?.note)
        XCTAssertNil(replay.items.first?.photoData)
        XCTAssertNil(replay.purchases.first?.actorID)
        XCTAssertNil(replay.purchases.first?.photoData)
        XCTAssertTrue(replay.watchReceipts.isEmpty)
        XCTAssertTrue(replay.confirmedDrafts.isEmpty)
        XCTAssertEqual(report.evaluations.first?.productsInHistory, 1)
        XCTAssertEqual(report.evaluations.first?.eligibleProducts, 0)
        XCTAssertNil(report.evaluations.first?.cachedRecommendationCount)
        XCTAssertEqual(report.schemaVersion, 3)
    }

    func testCachedDecisionsAreExportedWithoutSponsorAndDistinguishDisplayFromStorage() throws {
        let listID = ShoppingList.defaultID
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let product = Product(id: UUID(), name: "חלב", usualQuantity: 1)
        let purchase = Purchase(id: UUID(), productID: product.id, quantity: 1,
            purchasedAt: now.addingTimeInterval(-86400), sourceItemID: UUID())
        var data = ShoppingData(products: [product], purchases: [purchase])
        data.decisionBatches = [GroceryDecisionBatch(listID: listID, revision: "revision",
            generatedAt: now, provider: .jev, sponsor: "private-sponsor",
            sponsorID: "private-sponsor-id", recommendations: [product.id])]

        func report(_ valid: Bool) -> PredictionDiagnostics {
            PredictionDiagnostics(data: data, selectedListID: listID, now: now,
                cacheValidity: [listID: valid])
        }
        let visible = report(true)
        XCTAssertEqual(visible.evaluations.first?.cacheState, .displayable)
        XCTAssertEqual(visible.evaluations.first?.cachedRecommendationProductIDs, [product.id])
        XCTAssertEqual(visible.evaluations.first?.eligibleCachedRecommendationCount, 1)
        XCTAssertFalse(String(decoding: try visible.encoded(), as: UTF8.self).contains("private-sponsor"))
        XCTAssertEqual(report(false).evaluations.first?.cacheState, .stale)

        data.items.append(ShoppingItem(id: UUID(), productID: product.id, quantity: 1, addedAt: now))
        XCTAssertEqual(report(true).evaluations.first?.cacheState, .suppressed)
        XCTAssertEqual(report(true).evaluations.first?.eligibleCachedRecommendationCount, 0)
        data.decisionBatches[0].recommendations = []
        XCTAssertEqual(report(true).evaluations.first?.cacheState, .empty)
    }

    func testReportIncludesEachListAndEmptySavedDraftWithoutChangingInput() throws {
        let second = ShoppingList(id: UUID(), name: "סופר")
        let product = Product(id: UUID(), name: "לחם", usualQuantity: 1)
        var data = ShoppingData(lists: [ShoppingList(id: ShoppingList.defaultID, name: "קניות"), second],
            products: [product])
        let draft = ShoppingDraft(listID: second.id, entries: [])
        data.confirmedDrafts = [draft.token]
        let report = PredictionDiagnostics(data: data, selectedListID: second.id, drafts: [draft])
        XCTAssertEqual(report.evaluations.count, 2)
        XCTAssertEqual(report.selectedListID, second.id)
        XCTAssertEqual(report.cachedDrafts.first?.listID, second.id)
        XCTAssertEqual(report.cachedDrafts.first?.alreadyConfirmed, true)
        XCTAssertEqual(report.cachedDrafts.first?.entries.count, 0)
        XCTAssertEqual(data.confirmedDrafts, [draft.token])
        XCTAssertEqual(report.evaluations[1].productsInHistory, 0)
        XCTAssertNoThrow(try report.encoded())
    }
}
