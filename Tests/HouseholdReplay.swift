import Foundation
import CryptoKit

/// Test target only. No network, app state, secret or production fallback.
enum HouseholdReplay {
    struct Event: Codable {
        let purchase: Purchase
        let available: Date
        var reversed: Date? = nil
    }
    struct Pick: Codable {
        let label: String
        let amount: Int?
    }
    struct Recording: Codable {
        let digest: String
        let picks: [Pick]
    }
    typealias Provider = (String, GroceryDecisionContext, Date) throws -> Recording?
    static func digest(_ strategy: String, _ context: GroceryDecisionContext, at origin: Date) throws -> String {
        var bytes = Data("\(strategy)/\(origin.timeIntervalSince1970)/".utf8)
        bytes.append(try context.revisionData())
        return SHA256.hash(data: bytes).map { String(format: "%02x",$0) }.joined()
    }

    struct Score {
        var origins = 0, empty = 0, hits = 0, emitted = 0, eligibleFuture = 0, observed = 0
        var episodes = 0, episodeHits = 0, churn = 0, absoluteError = 0, amounts = 0
        var lead = 0.0
        var previous = Set<UUID>()
        var credited = Set<UUID>()
        mutating func score(_ ids: [UUID], context: GroceryDecisionContext, future: [Purchase],
                            quantities: [UUID:Int], at origin: Date, training: [Purchase]) {
            let eligible = Set(context.eligible.compactMap(context.productID(for:)))
            let actual = Set(future.map(\.productID))
            let chosen = Set(ids)
            origins += 1
            if ids.isEmpty { empty += 1 }
            emitted += ids.count
            observed += actual.count
            eligibleFuture += actual.intersection(eligible).count
            hits += chosen.intersection(actual).count
            if origins > 1 { churn += previous.symmetricDifference(chosen).count }
            episodes += chosen.subtracting(previous).count
            credited.formIntersection(chosen)
            for id in ids {
                guard let p = future.first(where: { $0.productID == id }) else { continue }
                if credited.insert(id).inserted { episodeHits += 1 }
                lead += p.purchasedAt.timeIntervalSince(origin)/86400
                if let q = quantities[id], let prior = training.last(where: { $0.productID == id }),
                   prior.unit == p.unit, (1...9999).contains(p.quantity) {
                    absoluteError += abs(q-p.quantity)
                    amounts += 1
                }
            }
            previous = chosen
        }
        var summary: String {
            func ratio(_ x: Int, _ n: Int) -> String { n == 0 ? "NA" : "\(x)/\(n)" }
            return "P=\(ratio(hits,emitted)) R=\(ratio(hits,eligibleFuture)) repeat=\(ratio(eligibleFuture,observed)) empty=\(ratio(empty,origins)) episodes=\(ratio(episodeHits,episodes)) churn=\(churn) MAE=\(ratio(absoluteError,amounts)) leadDays=\(hits == 0 ? "NA" : String(lead/Double(hits)))"
        }
    }

    struct Report {
        var scores = [String:Score]()
        var censored = [String:Int]()
        var unpaired = 0
        var unknownTiming = 0
    }

    static func run(_ events: [Event], list: UUID, origins: [Date], end: Date,
                    zone: TimeZone, provider: Provider = { _,_,_ in nil }) throws -> Report {
        var report = Report()
        let ordered = events.filter { $0.purchase.listID == list }.sorted {
            ($0.purchase.purchasedAt,$0.purchase.id.uuidString) < ($1.purchase.purchasedAt,$1.purchase.id.uuidString)
        }
        func snapshot(_ time: Date) -> [Purchase] {
            var seen = Set<UUID>()
            return ordered.filter { $0.available <= time && $0.purchase.purchasedAt <= time &&
                ($0.reversed ?? .distantFuture) > time && seen.insert($0.purchase.id).inserted }.map(\.purchase)
        }
        let observed = snapshot(end)
        for origin in Set(origins).sorted() {
            let train = snapshot(origin)
            // Purchase-only: never import today's names, aliases, active rows or preferences.
            let grouped = Dictionary(grouping: train, by: \.productID)
            let products = grouped.map { id,rows in
                Product(id: id, name: "item", usualQuantity: 1, preferredUnit: rows.last?.unit)
            }
            var data = ShoppingData(products: products, purchases: train)
            for i in data.products.indices.sorted(by: { products[$0].id.uuidString < products[$1].id.uuidString }).enumerated() {
                data.products[i.element].name = "item \(i.offset)"
            }
            let raw = GroceryDecisionContext(data: data, listID: list, now: origin, zone: zone, fullWindow: true)
            let rich = GroceryDecisionContext(data: data, listID: list, now: origin, evidence: true, zone: zone)
            guard raw.eligible == rich.eligible, let memory = rich.state.memory else { throw GroceryDecisionError.invalidResponse }
            let cap = GroceryDecisionContext.maxRecommendations
            var rankings = [String:[Pick]]()
            let profiles = memory.byLabel
            let pool = HouseholdEvidence.median(profiles.values.compactMap(\.medianGap))
            report.unknownTiming += profiles.values.filter { $0.typicalNextDay == nil }.count
            for name in ["A","B","Renewal"] {
                var weights = [String:Double]()
                for label in rich.eligible {
                    guard let p = profiles[label] else { continue }
                    let above = Double(p.lastAmount ?? 0) > (p.medianAmount ?? .infinity)
                    let gap = (above ? p.gapAfterAboveMedian : p.gapAfterOther)?.median ?? p.medianGap
                    var delay = gap ?? 28
                    if name == "Renewal", let pool, let gap {
                        let n = Double(p.trips-1)
                        delay = (gap*n + 2*pool)/(n+2)
                    }
                    let due = min(1,Double(p.age+1)/max(1,delay))
                    weights[label] = name == "A" ? Double(p.trips) : p.decayed * due
                }
                let sorted = weights.keys.sorted { a,b in
                    let lhs = weights[a] ?? 0, rhs = weights[b] ?? 0
                    return lhs == rhs ? a < b : lhs > rhs
                }
                rankings[name] = sorted.prefix(cap).map { Pick(label:$0,amount:profiles[$0]?.lastAmount) }
            }
            for (name,context) in [("C",raw),("D",rich)] {
                guard let recording = try provider(name,context,origin) else { continue }
                let picks = recording.picks
                guard recording.digest == (try digest(name,context,at: origin)), picks.count <= cap,
                      Set(picks.map(\.label)).count == picks.count else { throw GroceryDecisionError.invalidResponse }
                for pick in picks {
                    guard context.eligible.contains(pick.label), let id = context.productID(for: pick.label),
                          pick.amount.map({ context.supportedQuantities(for: id).contains($0) }) ?? true
                    else { throw GroceryDecisionError.invalidResponse }
                }
                rankings[name] = picks
            }
            if rankings["C"] == nil || rankings["D"] == nil {
                rankings["C"] = nil
                rankings["D"] = nil
                report.unpaired += 1
            }
            let future = observed.filter { $0.purchasedAt > origin }
            for window in ["3","7","basket"] {
                let target: [Purchase]
                if let days = Int(window) {
                    let stop = origin.addingTimeInterval(Double(days)*86400)
                    guard stop <= end else { report.censored[window,default:0] += 1; continue }
                    target = future.filter { $0.purchasedAt <= stop }
                } else {
                    guard let basket = ShoppingSession.groups(future).first, let last = basket.last,
                          end.timeIntervalSince(last.purchasedAt) >= ShoppingSession.inactivityThreshold
                    else { report.censored[window,default:0] += 1; continue }
                    target = basket
                }
                for (name,picks) in rankings {
                    let ids = picks.compactMap { rich.productID(for:$0.label) }
                    var amounts = [UUID:Int]()
                    for (id,pick) in zip(ids,picks) { amounts[id] = pick.amount }
                    report.scores[name+"-"+window,default:Score()].score(ids,context:rich,
                        future:target,quantities:amounts,at:origin,training:train)
                }
            }
        }
        return report
    }
}
