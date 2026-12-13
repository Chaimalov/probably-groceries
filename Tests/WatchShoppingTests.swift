import Foundation
import XCTest

final class WatchShoppingTests: XCTestCase {
    func testQueuedDismissalNeverRemovesPromotedManualRow() throws {
        let list = UUID(), product = UUID()
        var row = WatchShoppingSnapshot.Row(id: UUID(), name: "חלב", quantity: 1, unit: nil,
            section: "מקרר", note: nil, purchased: false, proposedProduct: product)
        let command = WatchPurchaseCommand(id: UUID(), itemID: row.id, listID: list,
            purchased: false, date: .now, proposedProduct: product, dismissed: true)
        let pending = try JSONDecoder().decode([WatchPurchaseCommand].self, from: JSONEncoder().encode([command]))
        var snapshot = WatchShoppingSnapshot(date: .now, selectedListID: list,
            lists: [.init(id: list, name: "קניות", tint: "green", sections: ["מקרר"], rows: [row])], receipts: [])
        XCTAssertTrue(snapshot.overlaying(pending).lists[0].rows.isEmpty)
        row.proposedProduct = nil
        snapshot.lists[0].rows = [row]
        XCTAssertEqual(snapshot.overlaying(pending).lists[0].rows.count, 1)
    }

    func testUrgencySurvivesTransferAndOfflinePurchase() throws {
        let list = UUID()
        let row = WatchShoppingSnapshot.Row(id: UUID(), name: "חלב", quantity: 3, unit: "ליטר",
            section: "מקרר", note: nil, purchased: false, isUrgent: true)
        let snapshot = WatchShoppingSnapshot(date: .now, selectedListID: list,
            lists: [.init(id: list, name: "קניות", tint: "green", sections: ["מקרר"], rows: [row])], receipts: [])
        let restored = try JSONDecoder().decode(WatchShoppingSnapshot.self, from: JSONEncoder().encode(snapshot))
        let buy = WatchPurchaseCommand(id: UUID(), itemID: row.id, listID: list, purchased: true, date: .now)
        let purchased = restored.overlaying([buy]).lists[0].rows[0]
        XCTAssertEqual(purchased.isUrgent, true)
        XCTAssertTrue(purchased.purchased)
        XCTAssertEqual(purchased.quantity, 3)
        XCTAssertEqual(purchased.unit, "ליטר")
    }

    func testLegacyWatchRowWithoutUrgencyStillDecodes() throws {
        let row = WatchShoppingSnapshot.Row(id: UUID(), name: "לחם", quantity: 2, unit: nil,
            section: "מאפייה", note: nil, purchased: false)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        json.removeValue(forKey: "isUrgent")
        let restored = try JSONDecoder().decode(WatchShoppingSnapshot.Row.self,
            from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(restored.isUrgent)
        XCTAssertEqual(restored.quantity, 2)
    }

    func testOfflineBuyThenUndoSurvivesStaleSnapshotAndPartialAcknowledgement() throws {
        let item = UUID(), list = UUID()
        let buy = WatchPurchaseCommand(id: UUID(), itemID: item, listID: list, purchased: true, date: .now)
        let undo = WatchPurchaseCommand(id: UUID(), itemID: item, listID: list, purchased: false, date: .now)
        let row = WatchShoppingSnapshot.Row(id: item, name: "חלב", quantity: 2, unit: "ליטר",
                                           section: "מקרר", note: nil, purchased: false)
        var snapshot = WatchShoppingSnapshot(date: .now, selectedListID: list,
            lists: [.init(id: list, name: "קניות", tint: "green", sections: ["מקרר"], rows: [row])], receipts: [])
        let queue = try JSONDecoder().decode([WatchPurchaseCommand].self, from: JSONEncoder().encode([buy, undo]))
        XCTAssertTrue(snapshot.overlaying([buy]).lists[0].rows[0].purchased)
        XCTAssertFalse(snapshot.overlaying(queue).lists[0].rows[0].purchased)
        snapshot.lists[0].rows[0].purchased = true
        let partial = WatchShoppingSnapshot(date: .now, selectedListID: list, lists: snapshot.lists, receipts: [buy.id])
        XCTAssertFalse(partial.overlaying(queue).lists[0].rows[0].purchased)
        XCTAssertEqual(partial.overlaying(queue).lists[0].rows[0].quantity, 2)
    }

    func testAcknowledgedOldBuyDoesNotOverrideLaterPhoneUndo() {
        let item = UUID(), list = UUID()
        let buy = WatchPurchaseCommand(id: UUID(), itemID: item, listID: list, purchased: true, date: .now)
        let row = WatchShoppingSnapshot.Row(id: item, name: "לחם", quantity: 1, unit: nil,
                                           section: "מאפייה", note: nil, purchased: false)
        let snapshot = WatchShoppingSnapshot(date: .now, selectedListID: list,
            lists: [.init(id: list, name: "קניות", tint: "blue", sections: ["מאפייה"], rows: [row])], receipts: [buy.id])
        XCTAssertFalse(snapshot.overlaying([buy]).lists[0].rows[0].purchased)
    }

    func testOldShoppingFilesDecodeAndWatchReceiptsPersist() throws {
        var data = try JSONDecoder().decode(ShoppingData.self, from: Data("{}".utf8))
        XCTAssertTrue(data.watchReceipts.isEmpty)
        data.watchReceipts = [UUID()]
        let restored = try JSONDecoder().decode(ShoppingData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(restored.watchReceipts, data.watchReceipts)
    }
}

