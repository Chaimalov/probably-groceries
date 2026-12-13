import Foundation
import XCTest

final class HouseholdTests: XCTestCase {
    let list = ShoppingList.defaultID
    let utc = TimeZone(secondsFromGMT:0)!
    func date(_ day: Int) -> Date { Date(timeIntervalSince1970:Double(20000+day)*86400+43200) }
    func id(_ index: Int) -> UUID {
        UUID(uuidString:String(format:"10000000-0000-0000-0000-%012d",index))!
    }
    func event(_ index: Int, _ day: Int, _ amount: Int = 1) -> Purchase {
        let row = id(10000 + day*100 + index)
        return Purchase(id:row,productID:id(index),quantity:amount,purchasedAt:date(day),sourceItemID:row)
    }

    func testRebuildAndUnits() throws {
        var rice = event(1,10,500)
        rice.unit = "g"
        let milk = Product(id:id(1), name:"milk", usualQuantity:1)
        let other = Product(id:id(2), name:"bread", usualQuantity:1)
        var extra = event(1,5,4)
        extra.id = id(300)
        var data = ShoppingData(products:[milk,other],items:[
            ShoppingItem(id:id(500),productID:other.id,quantity:1,addedAt:date(13))],
            purchases:[event(1,0),event(1,5),extra,rice,rice,event(2,5),event(1,20)])
        func input() -> GroceryDecisionContext {
            GroceryDecisionContext(data:data,listID:list,now:date(14),evidence:true,zone:utc)
        }
        let context = input()
        let profile = try XCTUnwrap(context.state.memory?.byLabel["p0"])
        XCTAssertEqual(profile.events,4)
        XCTAssertEqual(profile.trips,3)
        XCTAssertEqual(profile.medianGap,5)
        XCTAssertEqual(profile.mad,0)
        XCTAssertEqual(profile.amounts,["1":1])
        XCTAssertNil(profile.lastAmount)
        XCTAssertEqual(profile.associations?["p1"],[1,1,3])
        XCTAssertEqual(context.eligible,["p0"])
        XCTAssertEqual(context.state.products[0].events.count,2)
        data.purchases.reverse()
        XCTAssertEqual(try context.revisionData(),try input().revisionData())
        data.purchases.removeAll { $0.id == rice.id }
        XCTAssertNil(input().state.memory?.byLabel["p0"]?.typicalNextDay)
        let bytes = try GroceryDecisionContext.encoder.encode(context.state)
        XCTAssertFalse(String(decoding:bytes,as:UTF8.self).contains(milk.id.uuidString))
    }

    func testLocalDayAndUnknowns() throws {
        let zone = try XCTUnwrap(TimeZone(identifier:"Asia/Jerusalem"))
        let product = Product(id:id(1),name:"one",usualQuantity:1)
        var p = event(1,0)
        p.purchasedAt = try XCTUnwrap(ISO8601DateFormatter().date(from:"2026-03-26T21:30:00Z"))
        let now = p.purchasedAt.addingTimeInterval(23*3600)
        var data = ShoppingData(products:[product],purchases:[p])
        var d = Deferral(productID:id(1),until:now.addingTimeInterval(-1))
        d.recordedAt = p.purchasedAt
        d.origin = .manual
        data.deferrals = [d]
        let context = GroceryDecisionContext(data:data,listID:list,now:now,evidence:true,zone:zone)
        let profile = try XCTUnwrap(context.state.memory?.byLabel["p0"])
        XCTAssertEqual(profile.age,1)
        XCTAssertNil(profile.weekdays)
        XCTAssertNil(profile.medianGap)
        XCTAssertNil(profile.dismissedDaysAgo)
        XCTAssertNil(context.state.products.first?.lastDeferredDay)
        XCTAssertFalse(HouseholdEvidence.publish)
    }

    @MainActor
    func testBudget() async throws {
        let key = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:key))
        defer { defaults.removePersistentDomain(forName:key) }
        let budget = ForecastBudget(defaults:defaults,scope:list)
        for _ in 0..<4 { try budget.reserve(first:true,at:date(1)) }
        XCTAssertThrowsError(try budget.reserve(first:true,at:date(1)))
        for _ in 0..<20 { try budget.reserve(first:false,at:date(1)) }
        XCTAssertThrowsError(try budget.reserve(first:false,at:date(1)))
        try budget.reserve(first:true,at:date(2))
        try ForecastBudget(defaults:defaults,scope:id(3)).reserve(first:true,at:date(1))
    }

    func testArrivalUndoAndPrivacy() throws {
        let old = ShoppingData()
        var data = old
        var p = event(1,3)
        p.note = "secret"
        data.purchases = [p]
        data.observe(from:old,at:date(5),source:.sync)
        XCTAssertEqual(data.observations.first?.available,date(5))
        XCTAssertEqual(data.observations.first?.occurred,date(3))
        let prior = data
        data.observe(from:prior,at:date(6),source:.sync)
        XCTAssertEqual(data.observations.count,1)
        data.purchases = []
        data.observe(from:prior,at:date(7),source:.app)
        XCTAssertEqual(data.observations.last?.action,.reversed)
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(data.observations),as:UTF8.self).contains("secret"))
        XCTAssertEqual(SyncJournal.records(in:data),SyncJournal.records(in:old))
    }

    func testLockedSyntheticReplay() throws {
        var events = [HouseholdReplay.Event]()
        let periods = [5,7,11,14,21,9,6,12,17,8]
        for day in 0...126 {
            for (index,period) in periods.enumerated() {
                let interval = index == 2 && day > 70 ? 4 : period
                if (day + index) % interval == 0 {
                    let q = day == 60 && index == 0 ? 12 : 1
                    events.append(.init(purchase:event(index+1,day,q),available:date(day)))
                }
            }
        }
        events.append(.init(purchase:event(50,75),available:date(77)))
        for (split,days) in [("validation",42...76),("test",84...126)] {
            let report = try HouseholdReplay.run(events,list:list,origins:days.map(date),
                end:date(split == "test" ? 126 : 83),zone:utc)
            for key in report.scores.keys.sorted() {
                let value = try XCTUnwrap(report.scores[key])
                print("HOUSEHOLD synthetic \(split) \(key) \(value.summary)")
                XCTAssertLessThanOrEqual(value.hits,value.emitted)
                XCTAssertLessThanOrEqual(value.episodeHits,value.episodes)
            }
            XCTAssertNil(report.scores["D-7"])
            if split == "test" { XCTAssertEqual(report.censored["7"],7) }
        }
    }

    func testRecordedChoicesAndCensoring() throws {
        let events = [HouseholdReplay.Event(purchase:event(1,0),available:date(0)),
                      .init(purchase:event(2,1),available:date(4)),
                      .init(purchase:event(1,5),available:date(5))]
        let report = try HouseholdReplay.run(events,list:list,origins:[date(2),date(3)],end:date(11),zone:utc) {
            strategy, context, origin in
            XCTAssertEqual(context.eligible,["p0"])
            XCTAssertEqual(context.state.memory != nil,strategy == "D")
            return .init(digest:try HouseholdReplay.digest(strategy,context,at:origin),
                         picks:strategy == "D" ? [] : [.init(label:"p0",amount:1)])
        }
        XCTAssertEqual(report.scores["C-3"]?.episodes,1)
        XCTAssertEqual(report.scores["C-3"]?.hits,2)
        XCTAssertEqual(report.scores["D-3"]?.empty,2)
        XCTAssertTrue(report.scores["D-3"]?.summary.contains("P=NA") == true)
        XCTAssertThrowsError(try HouseholdReplay.run(events,list:list,origins:[date(2)],end:date(11),zone:utc) {
            _,_,_ in .init(digest:"stale",picks:[])
        })
    }
}
