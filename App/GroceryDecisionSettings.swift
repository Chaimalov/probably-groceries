import SwiftUI

struct GroceryDecisionSettings: View {
    @ObservedObject var store: ShoppingStore
    @ObservedObject private var service = GroceryDecisionService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var provider: GroceryDecisionProvider = .openAI
    @State private var key = ""
    @State private var sponsor = ""
    @State private var consent = false
    @State private var testing = false
    @State private var message: String?
    @State private var identityPreview: [ProductLearning.Review]?
    @State private var identityMessage: String?
    @State private var reviewingIdentities = false
    @State private var sectionPreview: [GrocerySectionDecision]?
    @State private var sectionMessage: String?
    @State private var reviewingSections = false
    @State private var routePreview: GroceryRouteDecision?
    @State private var routeMessage: String?
    @State private var reviewingRoute = false
    @State private var consolidationPreview: [GroceryConsolidation]?
    @State private var previousConsolidation: GroceryConsolidation?
    @State private var consolidationMessage: String?
    @State private var reviewingConsolidations = false
    @State private var operation: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(service.status(for: store), systemImage: "sparkles")
                    let now = Date.now
                    let context = GroceryDecisionContext(data: store.data, listID: store.selectedListID, now: now)
                    if let batch = service.cachedBatch(in: store.data, listID: store.selectedListID, context: context, now: now) {
                        Text("עודכן על ידי \(batch.sponsor) · \(batch.generatedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("המלצות חדשות דורשות חיבור לאינטרנט. המלצות שמורות מוצגות כל עוד הן בתוקף.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("ספק החלטות") {
                    Picker("ספק", selection: $provider) {
                        ForEach(GroceryDecisionProvider.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledContent("מודל", value: provider.model)
                    SecureField("מפתח API", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                    TextField("השם שלך לשותפים ברשימה", text: $sponsor)
                    Text("המפתח נשמר רק במכשיר הזה ונשלח ישירות לספק שבחרת. לרשימה מסתנכרנות רק התוצאות. החלפת החיבור תפעיל אותו לרשימה הנוכחית בלבד.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .disabled(testing)
                Section {
                    Toggle("אני מאשר שימוש בחשבון שלי להמלצות עבור ״\(store.currentList.name)״", isOn: $consent)
                        .tint(.green)
                    Text("לספק נשלחים שמות מוצרים, כמויות, יחידות, ימי קנייה ופרטי מוצרים פעילים או דחויים ברשימה זו. ההיסטוריה מוגבלת ל־500 קניות ב־180 ימים. יש לוודא שהשותפים מסכימים לשיתוף. בדיקת החיבור משתמשת בדוגמה. השימוש עשוי להיות בתשלום אצל הספק.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("בדיקת חיבור והפעלת המלצות") {
                        testing = true; message = nil
                        operation = Task { @MainActor in
                            defer { testing = false }
                            do {
                                try await service.connect(provider: provider, key: key, sponsor: sponsor, store: store)
                                key = ""
                                service.schedule(store: store)
                                message = "החיבור נבדק ונשמר."
                            } catch is CancellationError { } catch {
                                message = (error as? GroceryDecisionError)?.errorDescription
                                    ?? "לא הצלחנו לבדוק את החיבור. אפשר לנסות שוב."
                            }
                        }
                    }
                    .disabled(testing || service.busy || !service.online || !consent || key.isEmpty || !store.canGenerateRecommendations(for: store.selectedListID))
                    if testing { ProgressView("בודק חיבור…") }
                    if let message { Text(message).font(.footnote) }
                }
                if service.provider != nil {
                    Section {
                        Button("רענון המלצות לרשימה") { service.schedule(store: store, force: true) }
                            .disabled(!service.online || service.busy || !service.sponsors(store.selectedListID))
                        Button("ניתוק ומחיקת המפתח מהמכשיר", role: .destructive) {
                            do { try service.disconnect(store: store) }
                            catch { message = GroceryDecisionError.keyStorage.errorDescription }
                        }
                        .disabled(testing)
                        Text("החישוב פועל מהמכשיר שלך. כשהוא אינו זמין, השותפים מקבלים את ההמלצות האחרונות שעדיין בתוקף. הניתוק אינו מבטל מפתח באתר הספק.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                sectionReview
                routeReview
                identitySections
                consolidationReview
                Section {
                    Link("ניהול החשבון אצל הספק", destination: provider == .openAI
                         ? URL(string: "https://platform.openai.com/settings/organization/billing/overview")!
                         : URL(string: "https://openrouter.ai/settings/keys")!)
                    Text("עד 20 עדכוני המלצות שנשמרו ביום במכשיר. הספק מחיל בנפרד את מגבלות החיוב והקצב שלו.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("המלצות חכמות")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } } }
            .onAppear { provider = service.provider ?? .openAI; sponsor = service.sponsorName }
            .onChange(of: store.selectedListID) { _, _ in
                operation?.cancel()
                identityPreview = nil
                sectionPreview = nil
                routePreview = nil
                consolidationPreview = nil
                previousConsolidation = nil
            }
            .onDisappear { operation?.cancel(); key = "" }
        }
    }

    @ViewBuilder
    private var sectionReview: some View {
        if service.sponsors(store.selectedListID) {
            Section("סידור למקטעים") {
                Text("הספק מקבל שמות מוצרים, יחידות ומקטעי קנייה קודמים מהרשימה הנוכחית.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("הצעת מקטעים לפריטים") {
                    reviewingSections = true
                    sectionPreview = nil
                    sectionMessage = nil
                    operation = Task { @MainActor in
                        defer { reviewingSections = false }
                        do {
                            sectionPreview = try await service.previewSections(store: store)
                        } catch is CancellationError { } catch {
                            sectionMessage = (error as? GroceryDecisionError)?.errorDescription
                                ?? "לא הצלחנו להכין הצעות למקטעים."
                        }
                    }
                }
                .disabled(reviewingSections || testing || service.busy || !service.online)
                if reviewingSections { ProgressView("בודק מקטעים…") }
                if let sectionMessage { Text(sectionMessage).font(.footnote) }
                if let sectionPreview {
                    if sectionPreview.isEmpty {
                        Text("אין הצעות למקטעים כרגע.")
                    } else {
                        ForEach(sectionPreview, id: \.item.id) { decision in
                            LabeledContent(decision.productName, value: decision.section)
                        }
                        Button("אישור שיוך למקטעים") {
                            if store.approveSections(sectionPreview) {
                                self.sectionPreview = nil
                                sectionMessage = "הפריטים שויכו למקטעים."
                            } else {
                                sectionMessage = "ההצעות לא הוחלו. אפשר להכין הצעות מחדש."
                            }
                        }
                        .disabled(service.busy)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var routeReview: some View {
        if service.sponsors(store.selectedListID) {
            Section("סדר קנייה") {
                Text("הספק מקבל שמות מקטעים ואת סדר הסימון שלהם בקניות קודמות ברשימה הזו.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("הצעת סדר מקטעים") {
                    reviewingRoute = true
                    routePreview = nil
                    routeMessage = nil
                    operation = Task { @MainActor in
                        defer { reviewingRoute = false }
                        do {
                            routePreview = try await service.previewRoute(store: store)
                            if routePreview == nil { routeMessage = "אין כרגע הצעה לסדר חדש." }
                        } catch is CancellationError { } catch {
                            routeMessage = (error as? GroceryDecisionError)?.errorDescription
                                ?? "לא הצלחנו להכין הצעה לסדר מקטעים."
                        }
                    }
                }
                .disabled(reviewingRoute || testing || service.busy || !service.online)
                if reviewingRoute { ProgressView("בודק סדר מקטעים…") }
                if let routeMessage { Text(routeMessage).font(.footnote) }
                if let routePreview {
                    ForEach(routePreview.proposed, id: \.self) { Text($0) }
                    Button("אישור סדר המקטעים") {
                        if store.approveRoute(routePreview) {
                            self.routePreview = nil
                            routeMessage = "סדר המקטעים עודכן."
                        } else {
                            routeMessage = "הסדר לא הוחל. אפשר להכין הצעה מחדש."
                        }
                    }
                    .disabled(service.busy)
                }
            }
        }
    }

    @ViewBuilder
    private var consolidationReview: some View {
        if service.sponsors(store.selectedListID) {
            Section("כפילויות ברשימה הפעילה") {
                if store.sharedLists.contains(where: { $0.listID == store.selectedListID }) {
                    Text("איחוד שורות זמין כרגע ברשימות פרטיות.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Text("הבדיקה שולחת שמות וכמויות לספק המחובר.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("הצעת איחוד שורות") {
                    reviewingConsolidations = true
                    consolidationPreview = nil
                    consolidationMessage = nil
                    operation = Task { @MainActor in
                        defer { reviewingConsolidations = false }
                        do {
                            consolidationPreview = try await service.previewConsolidations(store: store)
                            if consolidationPreview?.isEmpty == true {
                                consolidationMessage = "אין כרגע הצעות לאיחוד שורות."
                            }
                        } catch is CancellationError { } catch {
                            consolidationMessage = (error as? GroceryDecisionError)?.errorDescription
                                ?? "לא הצלחנו להכין הצעות לאיחוד."
                        }
                    }
                }
                .disabled(reviewingConsolidations || testing || service.busy || !service.online
                    || store.sharedLists.contains { $0.listID == store.selectedListID })
                if reviewingConsolidations { ProgressView("בודק שורות…") }
                if let consolidationMessage {
                    Text(consolidationMessage).font(.footnote)
                }
                if let consolidationPreview {
                    ForEach(consolidationPreview, id: \.first.id) { decision in
                        if let merged = decision.merged {
                            VStack(alignment: .leading) {
                                Text(decision.name)
                                Text("כמויות בשורות: \(decision.first.quantity), \(decision.second.quantity). כמות אחרי האיחוד: \(merged.quantity) \(merged.unit ?? "")")
                                    .font(.footnote).foregroundStyle(.secondary)
                                Button("אישור איחוד השורות") {
                                    if store.approveConsolidation(decision) {
                                        previousConsolidation = decision
                                        self.consolidationPreview?.removeAll { $0 == decision }
                                        consolidationMessage = "השורות אוחדו."
                                    } else {
                                        consolidationMessage = "האיחוד לא אושר. אפשר לבדוק מחדש."
                                    }
                                }
                            }
                        }
                    }
                }
                if let previousConsolidation {
                    Button("ביטול איחוד השורות האחרון") {
                        if store.undoConsolidation(previousConsolidation) {
                            self.previousConsolidation = nil
                            consolidationMessage = "השורות שוחזרו."
                        } else {
                            consolidationMessage = "אי אפשר לשחזר את השורות לאחר שינוי ברשימה."
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var identitySections: some View {
        if service.sponsors(store.selectedListID) {
            Section("בדיקת כפילויות") {
                Text("בדיקה מקדימה שולחת שמות ויחידות לספק המחובר. היא בודקת עד 80 מוצרים עם התאמות אפשריות, בעדיפות למוצרים שברשימה הפעילה.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("בדיקת כפילויות ברשימה") {
                    reviewingIdentities = true
                    identityPreview = nil
                    identityMessage = nil
                    operation = Task { @MainActor in
                        defer { reviewingIdentities = false }
                        do {
                            let pairs = try await service.previewIdentities(store: store)
                            identityPreview = pairs
                        } catch is CancellationError { } catch {
                            identityMessage = (error as? GroceryDecisionError)?.errorDescription
                                ?? "לא הצלחנו לבדוק כפילויות. אפשר לנסות שוב."
                        }
                    }
                }
                .disabled(testing || reviewingIdentities || service.busy || !service.online)
                if reviewingIdentities { ProgressView("בודק מוצרים…") }
                if let identityMessage { Text(identityMessage).font(.footnote) }
                if let identityPreview {
                    if identityPreview.isEmpty { Text("לא נמצאו כפילויות בין המוצרים שנבדקו.") }
                    ForEach(identityPreview, id: \.self) { review in
                        let link = review.link
                        VStack(alignment: .leading) {
                            Text("\(link.sourceName) / \(link.targetName)")
                            if link.sourceUnit == link.targetUnit {
                                Button("אישור איחוד") {
                                    if store.approveIdentity(review) {
                                        self.identityPreview?.removeAll { $0 == review }
                                        identityMessage = "הזהויות אוחדו."
                                    } else {
                                        identityMessage = "האיחוד לא אושר. כדאי לבדוק את הרשימה מחדש."
                                    }
                                }
                            } else {
                                Text("יחידות שונות. נדרשת בדיקה לפני איחוד.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        Section {
            ForEach(store.data.products) { product in
                let links = (product.learningLinks ?? []).filter {
                    $0.listID == store.selectedListID && $0.policyVersion == ProductLearning.reviewedPolicy
                }
                ForEach(links, id: \.self) { link in
                    VStack(alignment: .leading) {
                        Text("\(link.sourceName) / \(link.targetName)")
                        Button("ביטול איחוד") {
                            if !store.undoIdentity(link, sourceID: product.id) {
                                identityMessage = "ביטול האיחוד לא נשמר."
                            }
                        }
                    }
                }
            }
        } header: { Text("איחודים שאושרו") }
    }
}
