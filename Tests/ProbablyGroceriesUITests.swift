import XCTest
import UIKit

final class ProbablyGroceriesUITests: XCTestCase {
    // The transparent principal item can remain in the accessibility tree.
    // Inspect the rendered title slot between the two glass button groups
    // on the dark, Hebrew iPhone 15 reference fixture instead.
    private func hasCompactTitle(_ app: XCUIApplication) throws -> Bool {
        let image = app.screenshot().image
        let scale = image.size.width / 393
        let rect = CGRect(x: 199, y: 69, width: 119, height: 24)
            .applying(CGAffineTransform(scaleX: scale * image.scale, y: scale * image.scale))
        let crop = try XCTUnwrap(image.cgImage?.cropping(to: rect))
        var pixels = [UInt8](repeating: 0, count: 119 * 24)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 119, height: 24,
                bitsPerComponent: 8, bytesPerRow: 119, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 119, height: 24))
        }
        return pixels.filter { $0 > 180 }.count > 20
    }

    private func verifyLivingListGestures() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(he)", "-AppleLocale", "he_IL"]
        app.launchEnvironment["UITEST_APPEARANCE"] = "dark"
        let list = UUID().uuidString, product = UUID().uuidString
        let now = Date().timeIntervalSinceReferenceDate
        let sections = ["מקרר"] + (1...20).map { "מדף \($0)" }
        let fixture: [String: Any] = [
            "lists": [["id": list, "name": "מכולת", "sections": sections, "decisionRecommendations": true] as [String: Any]],
            "products": [["id": product, "name": "חלב", "usualQuantity": 1] as [String: Any]],
            "purchases": [["id": UUID().uuidString, "sourceItemID": UUID().uuidString,
                           "productID": product, "listID": list, "quantity": 1,
                           "sectionName": "מקרר", "purchasedAt": now - 86400] as [String: Any]],
            "decisionBatches": [["listID": list, "revision": "test", "historyRevision": "test",
                                 "generatedAt": now - 60, "provider": "jev", "sponsor": "", "sponsorID": "test",
                                 "recommendations": [product]] as [String: Any]]
        ]
        app.launchEnvironment["UITEST_FIXTURE_JSON"] = String(data: try JSONSerialization.data(withJSONObject: fixture), encoding: .utf8)
        app.launch()
        defer { app.terminate() }
        let proposal = app.buttons["proposal-edit"]
        XCTAssertTrue(proposal.waitForExistence(timeout: 10))
        XCTAssertFalse(try hasCompactTitle(app))
        let start = proposal.frame.minY
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.5)
        capture(app, "01-list-compact")
        XCTAssertTrue(try hasCompactTitle(app))
        app.swipeDown()
        app.swipeDown()
        XCTAssertTrue(proposal.waitForExistence(timeout: 5))
        XCTAssertFalse(try hasCompactTitle(app))
        for _ in 0..<4 {
            XCTAssertEqual(proposal.frame.minY, start, accuracy: 2)
            Thread.sleep(forTimeInterval: 0.12)
        }
        XCTAssertTrue(proposal.waitForExistence(timeout: 5))
        let point = proposal.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        point.press(forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: 104, dy: 0)))
        let remove = app.buttons["הסרת המלצה"]
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        capture(app, "01-list-proposal-swipe")
        remove.tap()
        XCTAssertTrue(proposal.waitForNonExistence(timeout: 5))
    }

    func testRemindersFidelityAndStableCheckoff() throws {
        continueAfterFailure = false
        try verifyLivingListGestures()
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(he)", "-AppleLocale", "he_IL"]
        app.launchEnvironment["UITEST_APPEARANCE"] = "dark"
        let names = ["ירקות", "קפואים", "חלבי", "שימורים", "אפייה וחדפ"]
        let listID = UUID().uuidString
        let itemIDs = Dictionary(uniqueKeysWithValues: names.map { ($0, UUID().uuidString) })
        let fixture: [String: Any] = [
            "lists": [["id": listID, "name": "מכולת (קניות)", "sections": ["היום", "מאפייה"]]],
            "products": names.map { ["id": itemIDs[$0]!, "name": $0, "usualQuantity": 1] as [String: Any] },
            "items": names.enumerated().map { index, name in
                ["id": itemIDs[name]!, "productID": itemIDs[name]!, "quantity": 1,
                 "addedAt": 0, "listID": listID, "sectionName": "היום", "manualOrder": index] as [String: Any]
            }
        ]
        app.launchEnvironment["UITEST_FIXTURE_JSON"] = String(data: try! JSONSerialization.data(withJSONObject: fixture), encoding: .utf8)!
        app.launch()
        app.launchEnvironment.removeValue(forKey: "UITEST_FIXTURE_JSON")
        let checks = Dictionary(uniqueKeysWithValues: names.map { ($0, app.buttons["purchase-" + itemIDs[$0]!]) })
        XCTAssertTrue(checks[names[0]]!.waitForExistence(timeout: 10))
        let field = app.textFields["inlineAddField"]
        capture(app, "01-list-IMG_1162")
        app.buttons["אפשרויות נוספות"].tap()
        XCTAssertTrue(app.buttons["מקטע חדש"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["הצגת פרטי הרשימה"].exists)
        XCTAssertFalse(app.buttons["ארגון הרשימה"].exists)
        XCTAssertFalse(app.buttons["סידור מוצרים"].exists)
        capture(app, "02-menu-IMG_1163")
        // The presenting toolbar button becomes a PopUpButton while its native
        // menu is open. Dismiss through the unobstructed outside surface.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS[c] %@", "חיפוש", "search")).firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        let introduction = app.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "המשך", "להמשיך"])).firstMatch
        if introduction.waitForExistence(timeout: 2) { introduction.tap() }
        search.tap()
        // Each character triggers a filtered List diff. Wait for the native
        // field to publish the full value before checking the result rows.
        search.typeText("ירקות")
        let queryEntered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "ירקות"), object: search)
        XCTAssertEqual(XCTWaiter.wait(for: [queryEntered], timeout: 10), .completed)
        XCTAssertTrue(app.buttons["ירקות"].waitForExistence(timeout: 5))
        let filtered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["קפואים"])
        XCTAssertEqual(XCTWaiter.wait(for: [filtered], timeout: 5), .completed)
        capture(app, "03-search-IMG_1164")
        let cancel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS[c] %@ OR label IN %@", "ביטול", "cancel", ["בטל", "סגירה", "סיום"])).firstMatch
        if cancel.exists { cancel.tap() }
        else {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: max(22, search.frame.minX / 2) - app.frame.minX,
                                       dy: search.frame.midY - app.frame.minY)).tap()
        }
        XCTAssertTrue(app.buttons["קפואים"].waitForExistence(timeout: 5))
        app.buttons["ירקות"].tap()
        XCTAssertTrue(app.textFields["שם המוצר"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["אפשרויות מוצר"].exists)
        capture(app, "04-focused-editor-IMG_1165")
        app.textFields["שם המוצר"].typeText("\n")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        capture(app, "05-keyboard-IMG_1166")
        field.typeText("לחם\n")
        field.typeText("ביצים\n")
        field.typeText("\n")
        XCTAssertTrue(app.buttons["לחם"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ביצים"].waitForExistence(timeout: 5))
        app.buttons["סיום עריכה"].tap()
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "נקנה ")).count, 7, "Empty Return must not persist a phantom item")
        // UICloudSharingController requires a signed iCloud device. Do not fake
        // the Reminders collaboration popover in the unsigned simulator.
        XCTAssertFalse(app.buttons["שיתוף הרשימה"].isEnabled)
        for (index, name) in names.enumerated() {
            let remaining = names.dropFirst(index + 1).map { checks[$0]! }
            let positions = remaining.map { $0.frame.minY }
            checks[name]!.tap()
            XCTAssertEqual(checks[name]!.value as? String, "נקנה")
            for (row, y) in zip(remaining, positions) {
                XCTAssertEqual(row.frame.minY, y, accuracy: 1, "A09: checking one row must not move the next target")
            }
        }
        capture(app, "07-stable-five-checkoffs")
        checks["ירקות"]!.tap()
        XCTAssertEqual(checks["ירקות"]!.value as? String, "לקנייה")
        app.terminate()
        app.launch()
        XCTAssertTrue(checks["ירקות"]!.waitForExistence(timeout: 5))
        XCTAssertFalse(checks["קפואים"]!.exists, "A stable re-entry releases completed placeholders")
        app.buttons["ירקות"].tap()
        let rename = app.textFields["שם המוצר"]
        rename.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "ירקות".count) + "ירקות טריים")
        app.buttons["סיום עריכה"].tap()
        XCTAssertTrue(app.buttons["ירקות טריים"].waitForExistence(timeout: 5))
        app.buttons["אפשרויות נוספות"].tap()
        tapVisibleMenuUndo(app)
        XCTAssertTrue(app.buttons["ירקות"].waitForExistence(timeout: 5), "Rename joins the system undo stack")
        app.buttons["ירקות"].swipeRight()
        if app.buttons["הסר"].exists { app.buttons["הסר"].tap() }
        XCTAssertFalse(checks["ירקות"]!.exists)
        app.buttons["אפשרויות נוספות"].tap()
        tapVisibleMenuUndo(app)
        XCTAssertTrue(checks["ירקות"]!.waitForExistence(timeout: 5), "Undo restores the deleted item without a duplicate")
    }

    private func tapVisibleMenuUndo(_ app: XCUIApplication) {
        // Native UIKit menu actions do not retain SwiftUI accessibility IDs.
        // Offscreen swipe actions share the label but cannot receive a tap.
        let query = app.buttons.matching(NSPredicate(format: "label == %@", "ביטול"))
        XCTAssertTrue(query.firstMatch.waitForExistence(timeout: 5))
        guard let action = query.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            XCTFail("The visible shopping Undo menu action is missing")
            return
        }
        action.tap()
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPreparationCloseResumeExcludeAndConfirmOnce() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["רשימה חדשה לחנות"].tap()
        let alert = app.alerts["רשימה חדשה לחנות"]
        alert.textFields["שם החנות"].typeText("Draft \(UUID().uuidString.prefix(6))")
        alert.buttons["יצירה"].tap()
        app.buttons["הוספת מוצר"].press(forDuration: 1)
        app.buttons.matching(identifier: "טיוטת קניות").firstMatch.tap()
        let field = app.textFields["מוצר נוסף"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Draft Milk 2 חב\n")
        let name = "Draft Milk"
        XCTAssertTrue(app.textFields["שם המוצר"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "החרגת", name)).firstMatch.tap()
        app.buttons.matching(identifier: "סגירה").firstMatch.tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", name)).firstMatch.exists)
        app.buttons["הוספת מוצר"].press(forDuration: 1)
        app.buttons.matching(identifier: "טיוטת קניות").firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "החזרת", name)).firstMatch.waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "החזרת", name)).firstMatch.tap()
        app.buttons["אישור"].tap()
        let bought = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", name))
        let buy = bought.firstMatch
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        XCTAssertEqual(bought.count, 1)
        app.buttons["הוספת מוצר"].press(forDuration: 1)
        app.buttons.matching(identifier: "טיוטת קניות").firstMatch.tap()
        XCTAssertTrue(app.textFields["מוצר נוסף"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["שם המוצר"].exists, "Confirmed draft must not reopen as unfinished")
        app.buttons.matching(identifier: "סגירה").firstMatch.tap()
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Confirmed preparation"
        capture.lifetime = .keepAlways
        add(capture)
    }

    func testTouchAndHoldReordersWithoutBuyingAndSurvivesRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()
        let shop = "Drag \(UUID().uuidString.prefix(6))"
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["רשימה חדשה לחנות"].tap()
        let alert = app.alerts["רשימה חדשה לחנות"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.textFields["שם החנות"].typeText(shop)
        alert.buttons["יצירה"].tap()
        app.buttons["הוספת מוצר"].tap()
        let field = app.textFields["inlineAddField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        for name in ["Drag Alpha", "Drag Beta", "Drag Gamma"] {
            field.typeText(name + "\n")
            let buy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", name)).firstMatch
            XCTAssertTrue(buy.waitForExistence(timeout: 5))
        }
        // Relaunch closes the keyboard so drag uses the ordinary shopping state.
        app.terminate()
        app.launch()
        let alpha = app.buttons["Drag Alpha"]
        let gamma = app.buttons["Drag Gamma"]
        XCTAssertTrue(alpha.waitForExistence(timeout: 10))
        alpha.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.0, thenDragTo:
                gamma.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                    .withOffset(CGVector(dx: 0, dy: 8)),
                withVelocity: .slow, thenHoldForDuration: 1.0)
        let reordered = NSPredicate { _, _ in alpha.frame.minY > gamma.frame.minY }
        expectation(for: reordered, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "נקנה")).count, 3)
        XCTAssertFalse(app.buttons["ביטול"].exists, "Reorder must not create purchase history")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Touch and hold reorder"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.terminate()
        app.launch()
        XCTAssertTrue(alpha.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(alpha.frame.minY, gamma.frame.minY)
        for name in ["Drag One", "Drag Two"] {
            app.buttons["אפשרויות נוספות"].tap()
        app.buttons["מקטע חדש"].tap()
            let sectionAlert = app.alerts["מקטע חדש"]
            XCTAssertTrue(sectionAlert.waitForExistence(timeout: 5))
            sectionAlert.textFields["שם המקטע"].typeText(name)
            sectionAlert.buttons["יצירה"].tap()
        }
        let one = app.staticTexts["Drag One"]
        let two = app.staticTexts["Drag Two"]
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        XCTAssertTrue(two.waitForExistence(timeout: 5))
        one.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.0, thenDragTo:
                two.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                    .withOffset(CGVector(dx: 0, dy: 4)),
                withVelocity: .slow, thenHoldForDuration: 1.0)
        expectation(for: NSPredicate { _, _ in one.frame.minY > two.frame.minY }, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        app.terminate()
        app.launch()
        XCTAssertTrue(one.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(one.frame.minY, two.frame.minY, "Section order must also persist")
        for appearance in ["Light", "Dark"] {
            app.terminate()
            app.launchArguments = ["-ui-testing"]
            app.launchEnvironment["UITEST_APPEARANCE"] = appearance.lowercased()
            app.launch()
            XCTAssertTrue(alpha.waitForExistence(timeout: 10))
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: app.frame.width * 0.3, dy: alpha.frame.midY))
            let end = origin.withOffset(CGVector(dx: app.frame.width * 0.65, dy: alpha.frame.midY))
            start.press(forDuration: 0.05, thenDragTo: end)
            XCTAssertTrue(app.buttons["הסר"].waitForExistence(timeout: 5))
            let swipe = XCTAttachment(screenshot: app.screenshot())
            swipe.name = "Icon swipe actions - \(appearance)"
            swipe.lifetime = .keepAlways
            add(swipe)
        }
    }

    func testInlineAddEnterPurchaseUndoAndPersistence() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()

        let first = "Milk \(UUID().uuidString.prefix(8))"
        let second = "Bread \(UUID().uuidString.prefix(8))"
        app.buttons["הוספת מוצר"].tap()
        let field = app.textFields["inlineAddField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(first + " 5 יח׳")
        app.buttons["newItemQuantityButton"].tap()
        XCTAssertEqual(app.staticTexts["newItemQuantity"].label, "5")
        for _ in 0..<4 { app.buttons["הפחתת כמות למוצר חדש"].tap() }
        XCTAssertEqual(app.staticTexts["newItemQuantity"].label, "1")
        field.typeText("\n")
        let buy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", first)).firstMatch
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        XCTAssertTrue(field.exists, "Enter should keep inline add available")
        field.typeText(second + "\n")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", second)).firstMatch.waitForExistence(timeout: 10))

        let details = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "עריכת כמות", first)).firstMatch
        details.tap()
        app.buttons["הגדלת כמות"].tap()
        XCTAssertEqual(app.staticTexts["inlineQuantity"].label, "2")
        app.buttons["בחירת יחידת מידה"].tap()
        app.buttons["חבילות"].tap()
        let note = app.descendants(matching: .any)["itemNoteField"]
        note.tap()
        note.typeText("ללא סוכר")

        app.terminate()
        app.launch()
        XCTAssertTrue(buy.waitForExistence(timeout: 10), "Items should survive relaunch")
        details.tap()
        XCTAssertEqual(app.staticTexts["inlineQuantity"].label, "2")
        XCTAssertEqual(app.buttons["בחירת יחידת מידה"].value as? String, "חבילות")
        XCTAssertTrue(app.descendants(matching: .any)["itemNoteField"].exists)
        buy.tap()
        XCTAssertTrue(app.buttons["ביטול"].waitForExistence(timeout: 10))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["הגדרות"].tap()
        app.switches["הצגת נקנו לאחרונה"].tap()
        app.buttons["סיום"].tap()
        XCTAssertFalse(app.buttons["ביטול"].exists)
        app.terminate()
        app.launch()
        XCTAssertFalse(app.buttons["ביטול"].exists, "Visibility preference should survive relaunch")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["הגדרות"].tap()
        app.switches["הצגת נקנו לאחרונה"].tap()
        app.buttons["סיום"].tap()
        XCTAssertTrue(app.buttons["ביטול"].waitForExistence(timeout: 10), "Hiding purchases must not delete their events")
        app.buttons["ביטול"].tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        buy.tap()
        app.buttons["אפשרויות נוספות"].tap()
        let systemUndo = app.buttons["ביטול סימון כנקנה"]
        XCTAssertTrue(systemUndo.isEnabled)
        systemUndo.tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 10), "System undo restores the purchased row")
    }

    func testInlineEditorFocusAndAdaptiveLayout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()
        let name = "Editor \(UUID().uuidString.prefix(8))"
        app.buttons["הוספת מוצר"].tap()
        let field = app.textFields["inlineAddField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["הגדלת כמות למוצר חדש"].exists)
        field.typeText(name)
        app.buttons["הערה"].tap()
        let draftNote = app.descendants(matching: .any)["newItemNoteField"]
        XCTAssertTrue(draftNote.waitForExistence(timeout: 5))
        draftNote.tap()
        draftNote.typeText("Original note")
        app.buttons["סיום עריכה"].tap()
        let buy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", name)).firstMatch
        XCTAssertTrue(buy.waitForExistence(timeout: 5), "Done must commit a nonempty draft")
        XCTAssertFalse(field.exists, "A finished editor must leave no permanent input row")
        app.buttons[name].tap()
        let rename = app.textFields["שם המוצר"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.typeText(" Updated")
        let note = app.descendants(matching: .any)["itemNoteField"]
        note.tap()
        note.typeText(" Updated")
        let editedNote = note.value as? String
        XCTAssertTrue(editedNote?.contains("Original note") == true)
        XCTAssertTrue(editedNote?.contains("Updated") == true)
        XCTAssertTrue(note.exists, "Moving focus to the note must keep this editor open")
        app.buttons["סיום עריכה"].tap()
        let updated = name + " Updated"
        XCTAssertTrue(app.buttons[updated].waitForExistence(timeout: 5))
        app.buttons[updated].tap()
        app.buttons["פרטי מוצר"].tap()
        XCTAssertTrue(app.textFields["אופציונלי"].waitForExistence(timeout: 5))
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(app.buttons["אפשרויות נוספות"].isHittable, "The list stays accessible beside the iPad inspector")
        }
        let details = XCTAttachment(screenshot: app.screenshot())
        details.name = "Adaptive item details"
        details.lifetime = .keepAlways
        add(details)
        app.buttons.matching(identifier: "סגירה").firstMatch.tap()
        app.buttons["סיום עריכה"].tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons[updated].waitForExistence(timeout: 10))
        app.buttons[updated].tap()
        XCTAssertEqual(app.descendants(matching: .any)["itemNoteField"].value as? String, editedNote)
        app.buttons["סיום עריכה"].tap()

        // Return in a saved row starts a focused draft directly below it.
        app.buttons[updated].tap()
        let inserted = "Between \(UUID().uuidString.prefix(6))"
        app.textFields["שם המוצר"].typeText("\n")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(inserted + "\n")
        XCTAssertTrue(app.buttons[inserted].waitForExistence(timeout: 5), "Return must focus the new row without a tap")
        XCTAssertTrue(field.exists, "Return must continue adding after the inserted row")
        app.buttons["סיום עריכה"].tap()
        XCTAssertLessThan(app.buttons[updated].frame.minY, app.buttons[inserted].frame.minY)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons[inserted].waitForExistence(timeout: 10), "Inserted rows persist")
        XCTAssertLessThan(app.buttons[updated].frame.minY, app.buttons[inserted].frame.minY)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", updated)).firstMatch.tap()
        XCTAssertTrue(app.buttons["ביטול"].waitForExistence(timeout: 5))
        app.buttons.matching(identifier: "ביטול").firstMatch.tap()
        XCTAssertTrue(app.buttons[updated].waitForExistence(timeout: 5))
    }

    func testMultipleSelectionFlagsItemsTogether() {
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()

        let first = "Milk \(UUID().uuidString.prefix(8))"
        let second = "Bread \(UUID().uuidString.prefix(8))"
        app.buttons["הוספת מוצר"].tap()
        let field = app.textFields["inlineAddField"]
        field.tap()
        field.typeText(first + "\n")
        field.typeText(second + "\n")
        app.buttons["אפשרויות נוספות"].tap()
        app.buttons["בחירת פריטים"].tap()
        app.staticTexts[first].tap()
        app.staticTexts[second].tap()
        XCTAssertTrue(app.staticTexts["2 נבחרו"].waitForExistence(timeout: 5))
        app.buttons["דגל"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", first)).firstMatch.waitForExistence(timeout: 5))
    }

    func testSectionCreationAndStoreSwitching() {
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()

        let section = "Dairy \(UUID().uuidString.prefix(6))"
        let shop = "Corner \(UUID().uuidString.prefix(6))"
        app.buttons["אפשרויות נוספות"].tap()
        app.buttons["מקטע חדש"].tap()
        let sectionAlert = app.alerts["מקטע חדש"]
        XCTAssertTrue(sectionAlert.waitForExistence(timeout: 10))
        sectionAlert.textFields["שם המקטע"].typeText(section)
        sectionAlert.buttons["יצירה"].tap()
        XCTAssertTrue(app.staticTexts[section].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["הוספת מוצר"].exists, "Empty sections appear in normal shopping mode")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[section].waitForExistence(timeout: 10), "Empty sections remain visible after relaunch")

        app.buttons["הוספת מוצר"].tap()
        let item = "Eggs \(UUID().uuidString.prefix(6))"
        let field = app.textFields["inlineAddField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(item)
        app.buttons["בחירת מקטע למוצר חדש"].tap()
        app.buttons[section].tap()
        field.tap()
        field.typeText("\n")
        app.buttons["סיום עריכה"].tap()
        let buy = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", item, "נקנה")).firstMatch
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "List with section and compact rows"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let header = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", section, "מוצרים")).firstMatch
        header.tap()
        XCTAssertFalse(buy.exists)
        header.tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        app.buttons[item].tap()
        app.textFields["שם המוצר"].typeText("\n")
        let nextItem = "Next \(UUID().uuidString.prefix(6))"
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(nextItem + "\n")
        app.buttons["סיום עריכה"].tap()
        let nextBuy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "נקנה", nextItem)).firstMatch
        XCTAssertTrue(nextBuy.waitForExistence(timeout: 5))
        XCTAssertLessThan(buy.frame.minY, nextBuy.frame.minY)
        header.tap()
        XCTAssertFalse(nextBuy.exists, "Return must add to the same section")
        header.tap()
        XCTAssertTrue(nextBuy.waitForExistence(timeout: 5))
        nextBuy.tap()
        buy.tap()
        XCTAssertTrue(header.exists, "Purchasing the last product must leave its section visible")

        app.buttons["אפשרויות נוספות"].tap()
        XCTAssertFalse(app.buttons["סידור מוצרים"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["רשימה חדשה לחנות"].tap()
        let alert = app.alerts["רשימה חדשה לחנות"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.textFields["שם החנות"].typeText(shop)
        alert.buttons["יצירה"].tap()
        XCTAssertTrue(app.staticTexts[shop].waitForExistence(timeout: 10))

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["הגדרות"].tap()
        app.buttons["צבע וסמל הרשימה"].tap()
        let blue = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "blue")).firstMatch
        let basket = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "basket")).firstMatch
        blue.tap()
        basket.tap()
        app.buttons["שמירה"].tap()
        app.terminate()
        app.launch()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["הגדרות"].tap()
        app.buttons["צבע וסמל הרשימה"].tap()
        XCTAssertTrue(blue.isSelected)
        XCTAssertTrue(basket.isSelected)
    }
    func testSettingsAutocompleteAndListDeletion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()
        let shop = "Temporary \(UUID().uuidString.prefix(6))"
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["רשימה חדשה לחנות"].tap()
        let alert = app.alerts["רשימה חדשה לחנות"]
        alert.textFields["שם החנות"].typeText(shop)
        alert.buttons["יצירה"].tap()
        let item = "Cocoa \(UUID().uuidString.prefix(6))"
        app.buttons["הוספת מוצר"].tap()
        let field = app.textFields["inlineAddField"]
        field.typeText(item + "\n")
        app.buttons["סיום עריכה"].tap()
        app.buttons["נקנה " + item].tap()
        app.buttons["הוספת מוצר"].tap()
        field.typeText("Cocoa")
        let completion = app.buttons["הוספת " + item]
        XCTAssertTrue(completion.waitForExistence(timeout: 5))
        completion.tap()
        XCTAssertTrue(app.buttons["נקנה " + item].waitForExistence(timeout: 5))
        app.buttons["סיום עריכה"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        app.buttons["הגדרות"].tap()
        XCTAssertTrue(app.switches["הצעות בזמן ההקלדה"].waitForExistence(timeout: 5))
        app.swipeUp()
        app.buttons["מחיקת הרשימה"].tap()
        app.buttons["ביטול"].tap()
        XCTAssertTrue(app.navigationBars["הגדרות"].exists)
        app.buttons["מחיקת הרשימה"].tap()
        app.buttons.matching(identifier: "מחיקת הרשימה").allElementsBoundByIndex.last!.tap()
        XCTAssertFalse(app.navigationBars[shop].exists)
        app.terminate()
        app.launch()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "בחירת חנות")).firstMatch.tap()
        XCTAssertFalse(app.buttons[shop].exists, "A deleted list must not return after relaunch")
    }

}



