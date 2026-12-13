import Combine
import CryptoKit
import Foundation
import UIKit
import WidgetKit

@MainActor
final class ShoppingStore: ObservableObject {
    static let shared = ShoppingStore()
    struct WidgetNavigation: Identifiable {
        let id = UUID()
        var itemID: UUID? = nil
        var listID: UUID? = nil
        var openListOnly = false
        var openClarification = false
    }
    @Published var widgetNavigation: WidgetNavigation?

    private(set) var groceryRevision: UInt64 = 0
    @Published private(set) var data: ShoppingData {
        didSet {
            groceryRevision &+= 1
            proposalCache = nil
            orderedCache.removeAll(keepingCapacity: true)
            purchaseCache = nil
        }
    }
    // List rows and search read these repeatedly during a single layout.
    // Invalidate on every mutation, including CloudKit merges and undo.
    private var orderedCache: [UUID: [ShoppingItem]] = [:]
    private var purchaseCache: (list: UUID, events: [Purchase])?
    private var proposalCache: (list: UUID, date: Date, rows: [LivingProposal])?
    @Published private(set) var selectedListID: UUID
    @Published private(set) var storageError: String?
    var listInteractionActive = false
    private var loadFailed = false
    @Published private(set) var syncStatus: PersonalCloudSync.Status = .local

    private let fileURL: URL
    private let journalURL: URL
    private var observationSource: HouseholdObservation.Source = .app
    private var lastJournaledData: ShoppingData
    var syncJournal: SyncJournal
    lazy var cloudSync = PersonalCloudSync(store: self)

    var sharedLists: [SharedListBinding] { syncJournal.sharedLists ?? [] }
    var currentShare: SharedListBinding? { sharedLists.first { $0.listID == selectedListID } }

    func registerSharedList(_ binding: SharedListBinding) {
        var bindings = sharedLists
        if let index = bindings.firstIndex(where: { $0.listID == binding.listID }) {
            var updated = binding
            updated.keys.formUnion(bindings[index].keys)
            updated.canWrite = binding.canWrite ?? bindings[index].canWrite
            bindings[index] = updated
        } else { bindings.append(binding) }
        guard bindings != sharedLists else { return }
        syncJournal.sharedLists = bindings
        saveSyncMetadata()
    }

    // Each shared list has its own product identities and a globally unique
    // list ID. Two accounts' built-in default lists must never overwrite each other.
    func prepareCurrentListForSharing(ownerName: String) -> SharedListBinding {
        if let existing = currentShare { return existing }
        let oldID = selectedListID
        let newID = UUID()
        let keys = SharedListBinding.keys(in: data, listID: oldID)
        var productIDs: [UUID: UUID] = [:]
        for product in data.products where keys.contains("product_\(product.id.uuidString)") {
            var copy = product
            copy.id = UUID()
            productIDs[product.id] = copy.id
            data.products.append(copy)
        }
        if let index = data.lists.firstIndex(where: { $0.id == oldID }) { data.lists[index].id = newID }
        for index in data.items.indices where data.items[index].listID == oldID {
            data.items[index].listID = newID
            data.items[index].productID = productIDs[data.items[index].productID] ?? data.items[index].productID
        }
        for index in data.purchases.indices where data.purchases[index].listID == oldID {
            data.purchases[index].listID = newID
            data.purchases[index].productID = productIDs[data.purchases[index].productID] ?? data.purchases[index].productID
        }
        for index in data.deferrals.indices where data.deferrals[index].listID == oldID {
            data.deferrals[index].listID = newID
            data.deferrals[index].productID = productIDs[data.deferrals[index].productID] ?? data.deferrals[index].productID
        }
        var binding = SharedListBinding(listID: newID, zoneName: SharedListBinding.zoneName(for: newID),
                                        ownerName: ownerName, isOwner: true)
        binding.includeRecords(in: data)
        syncJournal.sharedLists = sharedLists + [binding]
        if UserDefaults.standard.string(forKey: GroceryCapture.defaultListKey) == oldID.uuidString {
            UserDefaults.standard.set(newID.uuidString, forKey: GroceryCapture.defaultListKey)
        }
        selectedListID = newID
        UserDefaults.standard.set(newID.uuidString, forKey: "selectedShoppingListID")
        persist()
        return binding
    }

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let path = directory.appendingPathComponent("shopping.json")
        fileURL = path
        journalURL = directory.appendingPathComponent("sync-journal.json")
        let loadedData: ShoppingData
        #if targetEnvironment(simulator)
        let fixture = ProcessInfo.processInfo.arguments.contains("-ui-testing")
            ? ProcessInfo.processInfo.environment["UITEST_FIXTURE_JSON"]?.data(using: .utf8) : nil
        if fixture != nil {
            UserDefaults.standard.set(true, forKey: "groupShoppingByCategory")
            UserDefaults.standard.set("{}", forKey: "collapsedShoppingSections")
        }
        #else
        let fixture: Data? = nil
        #endif
        do {
            if let fixture {
                loadedData = try JSONDecoder().decode(ShoppingData.self, from: fixture)
            } else if FileManager.default.fileExists(atPath: path.path) {
                loadedData = try JSONDecoder().decode(ShoppingData.self, from: Data(contentsOf: path))
            } else { loadedData = ShoppingData() }
        } catch {
            loadedData = ShoppingData()
            loadFailed = true
            storageError = "לא ניתן לפתוח את הרשימה שנשמרה. הנתונים המקוריים לא הוחלפו."
        }
        let savedID = UserDefaults.standard.string(forKey: "selectedShoppingListID")
            .flatMap(UUID.init(uuidString:))
        let listID = loadedData.lists.contains(where: { $0.id == savedID })
            ? savedID! : loadedData.lists.first?.id ?? ShoppingList.defaultID
        data = loadedData
        lastJournaledData = loadedData
        syncJournal = (try? Data(contentsOf: journalURL))
            .flatMap { try? JSONDecoder().decode(SyncJournal.self, from: $0) } ?? SyncJournal()
        if fixture != nil { syncJournal = SyncJournal() }
        syncJournal.recoverVoiceRevisions(in: loadedData)
        syncJournal.seed(loadedData)
        if var bindings = syncJournal.sharedLists {
            for index in bindings.indices { bindings[index].includeRecords(in: loadedData) }
            syncJournal.sharedLists = bindings
        }
        selectedListID = listID
        if !loadFailed { publishWidgetSnapshot() }
        migrateLegacyPhotos()
        if let index = data.lists.firstIndex(where: {
            $0.id == ShoppingList.defaultID && $0.name == "Groceries"
        }) {
            data.lists[index].name = "קניות"
            persist()
        }
    }

    var currentList: ShoppingList {
        data.lists.first { $0.id == selectedListID }
            ?? ShoppingList(id: ShoppingList.defaultID, name: "קניות")
    }

    func selectList(_ id: UUID) {
        guard data.lists.contains(where: { $0.id == id }) else { return }
        selectedListID = id
        UserDefaults.standard.set(id.uuidString, forKey: "selectedShoppingListID")
        GroceryDecisionService.shared.schedule(store: self)
        publishWidgetSnapshot()
        refreshBadge()
        PhoneWatchBridge.shared.publish(watchSnapshot())
    }

    func addList(name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let list = ShoppingList(id: UUID(), name: name)
        data.lists.append(list)
        persist()
        selectList(list.id)
    }

    func renameCurrentList(to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = data.lists.firstIndex(where: { $0.id == selectedListID }) else { return }
        data.lists[index].name = name
        persist()
    }

    var canDeleteCurrentList: Bool {
        !loadFailed && (currentShare == nil || currentShare?.isOwner == true)
    }

    func deleteCurrentList() {
        guard canDeleteCurrentList else { return }
        let id = selectedListID
        // Keep shared routing metadata so tombstones reach all participants.
        data.items.removeAll { $0.listID == id }
        data.purchases.removeAll { $0.listID == id }
        data.deferrals.removeAll { $0.listID == id }
        data.aisleMemory.removeAll { $0.listID == id }
        data.decisionBatches.removeAll { $0.listID == id }
        data.lists.removeAll { $0.id == id }
        if data.lists.isEmpty {
            data.lists.append(ShoppingList(id: UUID(), name: "קניות"))
        }
        persist()
        if let next = data.lists.first { selectList(next.id) }
    }

    func setAppearance(tintName: String, symbolName: String) {
        guard let index = data.lists.firstIndex(where: { $0.id == selectedListID }),
              Theme.listColors.contains(where: { $0.name == tintName }),
              Theme.listSymbols.contains(symbolName) else { return }
        data.lists[index].tintName = tintName
        data.lists[index].symbolName = symbolName
        persist()
    }

    var items: [ShoppingItem] { orderedItems(in: selectedListID) }

    private func orderedItems(in listID: UUID) -> [ShoppingItem] {
        if let cached = orderedCache[listID] { return cached }
        let positions = ShoppingRouteOrder.positions(from: data.purchases.filter { $0.listID == listID })
        let ordered = data.items.filter { $0.listID == listID }.sorted { left, right in
            switch (left.manualOrder, right.manualOrder) {
            case let (a?, b?) where a != b: return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
            switch (positions[left.productID], positions[right.productID]) {
            case let (a?, b?) where a != b: return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                if left.addedAt != right.addedAt { return left.addedAt < right.addedAt }
                return left.id.uuidString < right.id.uuidString
            }
        }
        orderedCache[listID] = ordered
        return ordered
    }
    var purchases: [Purchase] {
        if let cached = purchaseCache, cached.list == selectedListID { return cached.events }
        let events = data.purchases.filter { $0.listID == selectedListID }
            .sorted { $0.purchasedAt > $1.purchasedAt }
        purchaseCache = (selectedListID, events)
        return events
    }
    var recentPurchases: [Purchase] {
        Array(purchases.prefix(5))
    }

    func product(for id: UUID) -> Product? { data.products.first { $0.id == id } }

    func productBelongsToCurrentScope(_ product: Product) -> Bool {
        productBelongsToScope(product, listID: selectedListID)
    }

    private func productBelongsToScope(_ product: Product, listID: UUID) -> Bool {
        let key = "product_\(product.id.uuidString)"
        if let binding = sharedLists.first(where: { $0.listID == listID }) { return binding.keys.contains(key) }
        return !sharedLists.contains { $0.keys.contains(key) }
    }

    private func productScope(in listID: UUID) -> Set<UUID> {
        Set(data.products.filter { productBelongsToScope($0, listID: listID) }.map(\.id))
    }

    func matchingProducts(_ query: String) -> [Product] {
        let value = Self.normalize(query)
        guard !value.isEmpty else { return [] }
        return data.products.filter {
            Self.normalize($0.name).localizedStandardContains(value) &&
            productBelongsToCurrentScope($0)
        }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @discardableResult
    func add(name: String, quantity: Int, category: String? = nil,
             department: String? = nil, urgent: Bool = false) -> ShoppingItem? {
        let scope = productScope(in: selectedListID)
        guard !loadFailed, let item = data.insertItem(name: name, quantity: quantity, category: category,
                                                department: department, urgent: urgent, listID: selectedListID, productScope: scope) else { return nil }
        persist()
        return item
    }

    var voiceWritableLists: [ShoppingList] {
        guard !loadFailed, syncStatus != .accountChanged else { return [] }
        return GroceryCapture.writableLists(in: data, bindings: sharedLists)
    }

    enum CaptureError: Error { case listUnavailable, invalidInput, saveFailed }

    func captureGrocery(_ rawName: String, quantity: Int?, unit: String?, listID: UUID,
                        requestID: UUID?, now: Date = .now) throws -> (item: String, list: String) {
        guard !loadFailed else { throw CaptureError.saveFailed }
        guard let list = voiceWritableLists.first(where: { $0.id == listID }) else {
            throw CaptureError.listUnavailable
        }
        let parsed = quantity == nil ? ShoppingInputParser.parseDictation(rawName) : ShoppingInputParser.parse(rawName)
        let amount = quantity ?? parsed.quantity
        let rawUnit = unit?.trimmingCharacters(in: .whitespacesAndNewlines)
        let measuredIn = rawUnit.flatMap { $0.isEmpty ? nil : (ShoppingInputParser.unit(for: $0) ?? $0) } ?? parsed.unit
        guard !parsed.name.isEmpty, (1...9999).contains(amount), (measuredIn?.count ?? 0) <= 24 else {
            throw CaptureError.invalidInput
        }

        // The system doesn't supply a stable invocation ID. Automations can
        // supply one. Siri uses a short, input-specific replay window instead.
        let signature = try JSONEncoder().encode([listID.uuidString, GroceryCapture.normalize(parsed.name),
                                                  String(amount), measuredIn ?? ""])
        let fingerprint = Data(SHA256.hash(data: signature)).base64EncodedString()
        let key = requestID?.uuidString ?? fingerprint
        let cutoff = now.addingTimeInterval(requestID == nil ? -2 : -86400)
        if let receipt = GroceryCapture.receipt(for: key, in: data.voiceReceipts, since: cutoff) {
            guard receipt.fingerprint == fingerprint else { throw CaptureError.invalidInput }
            if storageError != nil { saveLocal() }
            cloudSync.resumeAfterCapture()
            return (parsed.name, list.name)
        }

        let previousData = data
        let previousJournal = syncJournal
        let scope = productScope(in: listID)
        guard data.insertItem(name: parsed.name, quantity: amount, category: nil, department: nil, urgent: false,
                         listID: listID, productScope: scope, voice: true, unit: measuredIn) != nil else { throw CaptureError.invalidInput }
        recordLocalChanges(at: now, source: .siri)
        let revisions = syncJournal.revisions.values.filter { previousJournal.revisions[$0.key] != $0 }
        data.voiceReceipts.removeAll { $0.date < now.addingTimeInterval(-86400) }
        data.voiceReceipts.append(GroceryCapture.Receipt(key: key, date: now, fingerprint: fingerprint, revisions: Array(revisions)))
        // The item and replay receipt share one atomic write. If the second
        // file write fails, the receipt can restore its journal revisions.
        guard saveLocal() else {
            data = previousData
            syncJournal = previousJournal
            lastJournaledData = previousData
            throw CaptureError.saveFailed
        }
        lastJournaledData = data
        cloudSync.resumeAfterCapture()
        ProductDecisionService.shared.schedule(store: self)
        GroceryDecisionService.shared.schedule(store: self)
        return (parsed.name, list.name)
    }


    enum RecipeImportError: Error {
        case listUnavailable, incompatibleItem(String), saveFailed
    }

    func importRecipeIngredients(_ ingredients: [RecipeIngredientExchange.Ingredient], listID: UUID) throws {
        guard voiceWritableLists.contains(where: { $0.id == listID }) else {
            throw RecipeImportError.listUnavailable
        }
        let previous = data
        let previousJournal = syncJournal
        var updated = previous
        var scope = productScope(in: listID)
        for ingredient in ingredients {
            let amount = ingredient.shoppingQuantity ?? 1
            let unit = ingredient.shoppingUnit
            let normalized = GroceryCapture.normalize(ingredient.name)
            let product = updated.products.first { scope.contains($0.id) && GroceryCapture.normalize($0.name) == normalized }
            let existing = updated.items.first { $0.listID == listID && $0.productID == product?.id }
            if let existing {
                guard ingredient.shoppingQuantity != nil, existing.unit == unit,
                      !(unit == nil && !ingredient.unit.isEmpty), existing.quantity <= 9999 - amount else {
                    throw RecipeImportError.incompatibleItem(ingredient.name)
                }
            }
            guard let item = updated.insertItem(name: ingredient.name, quantity: amount, category: nil,
                                                department: nil, urgent: false, listID: listID, productScope: scope),
                  let index = updated.items.firstIndex(where: { $0.id == item.id }) else {
                throw RecipeImportError.incompatibleItem(ingredient.name)
            }
            scope.insert(item.productID)
            updated.items[index].unit = unit
            let note = ingredient.shoppingNote
            if !note.isEmpty && updated.items[index].note != note {
                updated.items[index].note = [updated.items[index].note, note].compactMap { $0 }.joined(separator: "\n")
            }
        }
        data = updated
        recordLocalChanges()
        guard saveLocal() else {
            data = previous
            syncJournal = previousJournal
            throw RecipeImportError.saveFailed
        }
        lastJournaledData = data
        cloudSync.schedule()
        ProductDecisionService.shared.schedule(store: self)
        GroceryDecisionService.shared.schedule(store: self)
    }

    var livingRows: [LivingProposal] {
        if let cache = proposalCache, cache.list == selectedListID,
           Date.now.timeIntervalSince(cache.date) < 30 { return cache.rows }
        let rows = data.proposals(in: selectedListID)
        proposalCache = (selectedListID, .now, rows)
        return rows
    }

    func add(_ suggestion: Suggestion) {
        if let row = livingRows.first(where: { $0.suggestion.id == suggestion.id }) {
            _ = promote(row)
        }
    }

    @discardableResult
    func promote(_ row: LivingProposal, buying: Bool = false) -> ShoppingItem? {
        guard canGenerateRecommendations(for: selectedListID),
              let current = data.proposals(in: selectedListID).first(where: { $0.id == row.id }) else { return nil }
        var item = current.item
        item.addedAt = .now
        data.items.append(item)
        if !buying { persist() }
        return item
    }

    func dismissProposal(_ row: LivingProposal) {
        guard canGenerateRecommendations(for: selectedListID),
              livingRows.contains(where: { $0.id == row.id }) else { return }
        recordRemoval(row.item, origin: .proposal)
        persist()
    }

    private func recordRemoval(_ item: ShoppingItem, origin: Deferral.Origin = .manual) {
        data.deferrals.removeAll { $0.productID == item.productID && $0.listID == item.listID }
        var removal = Deferral(productID: item.productID, until: .now.addingTimeInterval(3 * 86400), listID: item.listID)
        removal.origin = origin
        removal.recordedAt = .now
        data.deferrals.append(removal)
    }

    func remove(_ item: ShoppingItem) {
        retainSection(of: item)
        recordRemoval(item)
        data.items.removeAll { $0.id == item.id }
        if let name = item.photoFilename { try? FileManager.default.removeItem(at: photoDirectory.appendingPathComponent(name)) }
        persist()
    }

    func remove(_ item: ShoppingItem, undoManager: UndoManager?) {
        remove(Set([item.id]), undoManager: undoManager)
    }

    func remove(_ ids: Set<UUID>, undoManager: UndoManager?) {
        let originals = data.items.filter { ids.contains($0.id) }.map { item in
            var saved = item
            if saved.photoData == nil, let url = legacyPhotoURL(for: item) {
                saved.photoData = try? Data(contentsOf: url)
            }
            return saved
        }
        guard !originals.isEmpty else { return }
        let previousDeferrals = data.deferrals
        remove(ids)
        let removedDeferrals = data.deferrals
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] target in
            var restoredIDs: Set<UUID> = []
            for var item in originals {
                // Do not overwrite a newer row or restore into a deleted list.
                guard target.data.lists.contains(where: { $0.id == item.listID }),
                      !target.data.items.contains(where: { $0.id == item.id || ($0.listID == item.listID && $0.productID == item.productID) }),
                      !target.data.purchases.contains(where: { $0.sourceItemID == item.id }) else { continue }
                item.photoFilename = nil // Photo bytes above survive the removed legacy file.
                target.data.items.append(item)
                restoredIDs.insert(item.id)
                let matches: (Deferral) -> Bool = { $0.listID == item.listID && $0.productID == item.productID }
                // Only undo the deferral written by this deletion.
                if target.data.deferrals.first(where: matches) == removedDeferrals.first(where: matches) {
                    target.data.deferrals.removeAll(where: matches)
                    if let previous = previousDeferrals.first(where: matches) { target.data.deferrals.append(previous) }
                }
            }
            guard !restoredIDs.isEmpty else { return }
            target.persist()
            let restoredRows = target.data.items.filter { restoredIDs.contains($0.id) }
            undoManager?.registerUndo(withTarget: target) { [weak undoManager] target in
                guard restoredRows.allSatisfy({ row in
                    target.data.items.first(where: { $0.id == row.id }) == row
                }) else { return }
                target.remove(Set(restoredRows.map(\.id)), undoManager: undoManager)
            }
            undoManager?.setActionName(NSLocalizedString("מחיקת מוצרים", comment: "Undo deletion"))
        }
        undoManager?.setActionName(NSLocalizedString("מחיקת מוצרים", comment: "Undo deletion"))
    }

    func updateNote(of item: ShoppingItem, to value: String) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        data.items[index].note = value.isEmpty ? nil : value
        persist()
    }

    private var photoDirectory: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("ItemPhotos", isDirectory: true)
    }

    func legacyPhotoURL(for item: ShoppingItem) -> URL? {
        item.photoFilename.map { photoDirectory.appendingPathComponent($0) }
    }

    func photoURL(for item: ShoppingItem) -> URL? {
        if let bytes = item.photoData {
            let url = photoDirectory.appendingPathComponent("\(item.id.uuidString)-synced.jpg")
            try? FileManager.default.createDirectory(at: photoDirectory, withIntermediateDirectories: true)
            if (try? Data(contentsOf: url)) != bytes { try? bytes.write(to: url, options: .atomic) }
            return url
        }
        if let name = item.photoFilename {
            let url = photoDirectory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private func migrateLegacyPhotos() {
        guard !loadFailed else { return }
        var changed = false
        for index in data.items.indices where data.items[index].photoData == nil {
            if let name = data.items[index].photoFilename,
               let bytes = try? Data(contentsOf: photoDirectory.appendingPathComponent(name)),
               let image = UIImage(data: bytes), let encoded = ItemPhotoEncoder.encode(image) {
                data.items[index].photoData = encoded; changed = true
            }
        }
        for index in data.purchases.indices where data.purchases[index].photoData == nil {
            if let name = data.purchases[index].photoFilename,
               let bytes = try? Data(contentsOf: photoDirectory.appendingPathComponent(name)),
               let image = UIImage(data: bytes), let encoded = ItemPhotoEncoder.encode(image) {
                data.purchases[index].photoData = encoded; changed = true
            }
        }
        if changed { persist() }
    }

    func setPhoto(_ bytes: Data, for item: ShoppingItem) {
        guard let image = UIImage(data: bytes),
              let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        guard let jpeg = ItemPhotoEncoder.encode(image) else {
            storageError = "לא ניתן לצרף את התמונה. נסה תמונה אחרת."
            return
        }
        do {
            try FileManager.default.createDirectory(at: photoDirectory, withIntermediateDirectories: true)
            let name = "\(item.id.uuidString).jpg"
            try jpeg.write(to: photoDirectory.appendingPathComponent(name), options: .atomic)
            data.items[index].photoFilename = name
            data.items[index].photoData = jpeg
            persist()
        } catch { storageError = "לא ניתן לשמור את התמונה. נסה שוב." }
    }

    func removePhoto(from item: ShoppingItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        let name = data.items[index].photoFilename
        data.items[index].photoFilename = nil
        data.items[index].photoData = nil
        if let name { try? FileManager.default.removeItem(at: photoDirectory.appendingPathComponent(name)) }
        persist()
    }

    func rename(_ item: ShoppingItem, to newName: String) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = data.products.firstIndex(where: { $0.id == item.productID }),
              !data.products.contains(where: {
                  $0.id != item.productID && productBelongsToCurrentScope($0) &&
                    Self.normalize($0.name) == Self.normalize(name)
              }) else { return }
        data.products[index].name = name
        persist()
    }

    // Older items may introduce an aisle without a saved list section.
    // Keep that aisle after its final item is purchased or removed.
    private func retainSection(of item: ShoppingItem) {
        let name = section(for: item)
        guard name != "אחר",
              let index = data.lists.firstIndex(where: { $0.id == item.listID }),
              !data.lists[index].sections.contains(name) else { return }
        data.lists[index].sections.append(name)
    }

    func addSection(_ rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = data.lists.firstIndex(where: { $0.id == selectedListID }),
              !data.lists[index].sections.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame })
        else { return }
        data.lists[index].sections.append(name)
        data.lists[index].sectionAliases?.removeValue(forKey: name)
        persist()
    }

    var sectionNames: [String] { data.sectionNames(in: selectedListID) }

    @discardableResult
    func editSection(_ oldName: String, name: String, appearance: SectionAppearance) -> Bool {
        guard data.editSection(in: selectedListID, oldName: oldName, name: name, appearance: appearance) else { return false }
        persist()
        return true
    }

    func deleteSection(_ name: String, includingItems: Bool) {
        guard name != "אחר" else { return }
        if includingItems {
            for item in items where section(for: item) == name { recordRemoval(item) }
        }
        data.deleteSection(in: selectedListID, name: name, includingItems: includingItems)
        persist()
    }

    func setClarification(_ clarification: ItemClarification?, for item: ShoppingItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id && $0.listID == item.listID }) else { return }
        data.items[index].clarification = clarification
        persist()
    }

    func toggleUnavailable(_ item: ShoppingItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id && $0.listID == item.listID }) else { return }
        data.items[index].unavailable = !(data.items[index].unavailable ?? false)
        persist()
    }

    func moveSection(from source: IndexSet, to destination: Int) {
        guard let index = data.lists.firstIndex(where: { $0.id == selectedListID }) else { return }
        var sections = sectionNames.filter { $0 != "אחר" }
        sections.move(fromOffsets: source, toOffset: destination)
        data.lists[index].sections = sections
        persist()
    }

    func move(_ itemID: UUID, toSection section: String) {
        guard let index = data.items.firstIndex(where: { $0.id == itemID && $0.listID == selectedListID }) else { return }
        data.items[index].sectionName = section == "אחר" ? "" : section
        let productID = data.items[index].productID
        if let product = product(for: productID) {
            GroceryAisleMemory.record([(productID, GroceryAisleMemory(productName: product.name,
                section: section, recordedAt: .now, source: .manualMove))], listID: selectedListID, in: &data)
        }
        persist()
    }

    func section(for item: ShoppingItem) -> String {
        data.sectionName(for: item)
    }

    func place(_ itemID: UUID, inSection destination: String?, before targetID: UUID? = nil) {
        place([itemID], inSection: destination, relativeTo: targetID)
    }

    // Commit the entire drag in one persistence/sync operation. Keep the group's
    // visual order supplied by the caller, rather than finger pickup order.
    func place(_ itemIDs: [UUID], inSection destination: String?,
               relativeTo targetID: UUID? = nil, after: Bool = false) {
        let requested = Set(itemIDs)
        let validIDs = Set(items.map(\.id))
        var seen = Set<UUID>()
        let moving = itemIDs.filter { validIDs.contains($0) && seen.insert($0).inserted }
        guard !moving.isEmpty, targetID.map({ !requested.contains($0) }) ?? true,
              targetID == nil || items.contains(where: { $0.id == targetID }) else { return }
        var ordered = items.map(\.id).filter { !requested.contains($0) }
        for index in data.items.indices
            where data.items[index].listID == selectedListID && requested.contains(data.items[index].id) {
            data.items[index].needsVoiceAisle = nil
            if let destination {
                data.items[index].sectionName = destination == "אחר" ? "" : destination
            }
        }
        if let targetID, let position = ordered.firstIndex(of: targetID) {
            ordered.insert(contentsOf: moving, at: position + (after ? 1 : 0))
        } else if let destination,
                  let last = ordered.lastIndex(where: { id in
                      guard let item = data.items.first(where: { $0.id == id }) else { return false }
                      return section(for: item) == destination
                  }) {
            ordered.insert(contentsOf: moving, at: last + 1)
        } else {
            ordered.append(contentsOf: moving)
        }
        applyManualOrder(ordered)
    }

    func placeSection(_ name: String, relativeTo target: String, after: Bool) {
        guard name != target,
              let index = data.lists.firstIndex(where: { $0.id == selectedListID }) else { return }
        var sections = data.lists[index].sections
        for item in items {
            let used = section(for: item)
            if !sections.contains(used) { sections.append(used) }
        }
        guard sections.contains(name), sections.contains(target) else { return }
        sections.removeAll { $0 == name }
        let position = sections.firstIndex(of: target).map { $0 + (after ? 1 : 0) } ?? sections.count
        sections.insert(name, at: position)
        data.lists[index].sections = sections
        persist()
    }

    private func applyManualOrder(_ orderedIDs: [UUID]) {
        for (order, id) in orderedIDs.enumerated() {
            guard let index = data.items.firstIndex(where: { $0.id == id }) else { continue }
            data.items[index].manualOrder = order
        }
        persist()
    }

    func move(from source: IndexSet, to destination: Int, inSection section: String?) {
        let ordered = items
        var sectionIDs = ordered.filter { item in
            section == nil || self.section(for: item) == section
        }.map(\.id)
        sectionIDs.move(fromOffsets: source, toOffset: destination)
        var iterator = sectionIDs.makeIterator()
        let merged = ordered.map { item in
            if section == nil || self.section(for: item) == section {
                return iterator.next()!
            }
            return item.id
        }
        applyManualOrder(merged)
    }

    func setGrouping(for itemID: UUID, department: String?, category: String?) {
        guard let itemIndex = data.items.firstIndex(where: { $0.id == itemID && $0.listID == selectedListID }),
              let index = data.products.firstIndex(where: { $0.id == data.items[itemIndex].productID }) else { return }
        let trimmedCategory = category?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDepartment = department?.trimmingCharacters(in: .whitespacesAndNewlines)
        data.products[index].category = trimmedCategory?.isEmpty == false ? trimmedCategory : nil
        data.items[itemIndex].sectionName = trimmedDepartment?.isEmpty == false ? trimmedDepartment : ""
        persist()
    }

    func rename(_ item: ShoppingItem, to name: String, undoManager: UndoManager?) {
        guard let previous = product(for: item.productID)?.name else { return }
        rename(item, to: name)
        guard let updated = product(for: item.productID)?.name, updated != previous else { return }
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] target in
            guard target.product(for: item.productID)?.name == updated,
                  target.data.items.contains(where: { $0.id == item.id }) else { return }
            target.rename(item, to: previous, undoManager: undoManager)
        }
        undoManager?.setActionName(NSLocalizedString("שינוי שם מוצר", comment: "Undo rename"))
    }

    func toggleUrgent(_ item: ShoppingItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        data.items[index].isUrgent.toggle()
        persist()
    }

    func setUrgent(_ urgent: Bool, for ids: Set<UUID>) {
        for index in data.items.indices where ids.contains(data.items[index].id) {
            data.items[index].isUrgent = urgent
        }
        persist()
    }

    func remove(_ ids: Set<UUID>) {
        for item in data.items where ids.contains(item.id) {
            retainSection(of: item)
            recordRemoval(item)
            if let name = item.photoFilename {
                try? FileManager.default.removeItem(at: photoDirectory.appendingPathComponent(name))
            }
        }
        data.items.removeAll { ids.contains($0.id) }
        persist()
    }

    var categories: [String] {
        Array(Set(data.products.compactMap(\.category)))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var departments: [String] {
        Array(Set(data.products.compactMap(\.department)))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func updateQuantity(of item: ShoppingItem, to quantity: Int) {
        guard (1...9999).contains(quantity),
              let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        data.items[index].quantity = quantity
        persist()
    }

    func updateUnit(of item: ShoppingItem, to rawValue: String?) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        let trimmed = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = trimmed?.isEmpty == false ? String(trimmed!.prefix(24)) : nil
        data.items[index].unit = unit
        if let productIndex = data.products.firstIndex(where: { $0.id == item.productID }) {
            data.products[productIndex].preferredUnit = unit
        }
        persist()
    }

    func buy(_ item: ShoppingItem) { buy(item, at: .now) }

    // Only explicit actions in this window enter its system undo stack.
    // Widget/watch commands continue using the non-registering domain methods.
    func buy(_ item: ShoppingItem, undoManager: UndoManager?) {
        guard data.items.contains(where: { $0.id == item.id }),
              data.lists.contains(where: { $0.id == item.listID }) else { return }
        buy(item)
        guard let purchase = data.purchases.first(where: { $0.id == item.id }) else { return }
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] target in
            target.undo(purchase, undoManager: undoManager)
        }
        undoManager?.setActionName(NSLocalizedString("סימון כנקנה", comment: "Undo purchase"))
    }

    func undo(_ purchase: Purchase, undoManager: UndoManager?) {
        guard let current = data.purchases.first(where: { $0.id == purchase.id }),
              data.lists.contains(where: { $0.id == current.listID }) else { return }
        let previousItem = data.items.first {
            $0.productID == current.productID && $0.listID == current.listID
        }
        undo(current)
        if let restored = data.items.first(where: {
            $0.productID == current.productID && $0.listID == current.listID
        }) {
            undoManager?.registerUndo(withTarget: self) { [weak undoManager] target in
                target.redoPurchase(current, replacing: restored, previousItem: previousItem,
                                    undoManager: undoManager)
            }
            undoManager?.setActionName(NSLocalizedString("סימון כנקנה", comment: "Undo purchase"))
        }
    }

    private func redoPurchase(_ purchase: Purchase, replacing restored: ShoppingItem,
                              previousItem: ShoppingItem?, undoManager: UndoManager?) {
        // Preserve the original event time and any row that existed before undo.
        // A newer local/remote edit invalidates redo rather than being overwritten.
        guard data.lists.contains(where: { $0.id == purchase.listID }),
              data.items.first(where: { $0.id == restored.id }) == restored,
              !data.purchases.contains(where: { $0.id == purchase.id }) else { return }
        data.items.removeAll { $0.id == restored.id }
        if let previousItem { data.items.append(previousItem) }
        data.purchases.append(purchase)
        updateUsualQuantity(for: purchase.productID)
        persist()
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] target in
            target.undo(purchase, undoManager: undoManager)
        }
        undoManager?.setActionName(NSLocalizedString("סימון כנקנה", comment: "Undo purchase"))
    }

    private func buy(_ item: ShoppingItem, at date: Date) {
        guard let current = data.items.first(where: { $0.id == item.id }) else { return }
        retainSection(of: current)
        let route = orderedItems(in: current.listID)
        let frozen = ShoppingRouteOrder.frozenPositions(for: route)
        let originalOrder = frozen[current.id]
        // Assign only missing positions; existing rows keep their gaps and do
        // not create unrelated CloudKit revisions on every check-off.
        for visible in route where visible.manualOrder == nil {
            if let index = data.items.firstIndex(where: { $0.id == visible.id }) {
                data.items[index].manualOrder = frozen[visible.id]
            }
        }
        data.items.removeAll { $0.id == current.id }
        // Concurrent check-offs of the same active row converge to one event.
        data.purchases.append(Purchase(id: current.id, productID: current.productID,
                                       quantity: current.quantity, purchasedAt: date,
                                       sourceItemID: current.id, listID: current.listID,
                                       wasUrgent: current.isUrgent))
        let actor = UserDefaults.standard.string(forKey: "shoppingActorID") ?? UUID().uuidString
        UserDefaults.standard.set(actor, forKey: "shoppingActorID")
        data.purchases[data.purchases.count - 1].actorID = actor
        data.purchases[data.purchases.count - 1].originalOrder = originalOrder
        data.purchases[data.purchases.count - 1].photoData = current.photoData
        data.purchases[data.purchases.count - 1].note = current.note
        data.purchases[data.purchases.count - 1].photoFilename = current.photoFilename
        data.purchases[data.purchases.count - 1].unit = current.unit
        data.purchases[data.purchases.count - 1].sectionName = current.sectionName
        data.purchases[data.purchases.count - 1].shoppingPlace = current.shoppingPlace
        data.purchases[data.purchases.count - 1].clarification = current.clarification
        data.purchases[data.purchases.count - 1].unavailable = current.unavailable
        updateUsualQuantity(for: current.productID)
        persist()
    }

    func correctQuantity(of purchase: Purchase, to quantity: Int) {
        guard (1...9999).contains(quantity),
              let index = data.purchases.firstIndex(where: { $0.id == purchase.id }) else { return }
        data.purchases[index].quantity = quantity
        updateUsualQuantity(for: purchase.productID)
        persist()
    }

    func undo(_ purchase: Purchase) {
        guard let current = data.purchases.first(where: { $0.id == purchase.id }) else { return }
        data.purchases.removeAll { $0.id == purchase.id }
        if let index = data.items.firstIndex(where: {
            $0.productID == current.productID && $0.listID == current.listID
        }) {
            data.items[index].quantity += current.quantity
            data.items[index].isUrgent = data.items[index].isUrgent || current.wasUrgent
            data.items[index].photoData = data.items[index].photoData ?? current.photoData
            data.items[index].note = data.items[index].note ?? current.note
            data.items[index].photoFilename = data.items[index].photoFilename ?? current.photoFilename
            data.items[index].unit = data.items[index].unit ?? current.unit
            data.items[index].sectionName = data.items[index].sectionName ?? current.sectionName
            data.items[index].shoppingPlace = data.items[index].shoppingPlace ?? current.shoppingPlace
            data.items[index].clarification = data.items[index].clarification ?? current.clarification
            data.items[index].unavailable = data.items[index].unavailable ?? current.unavailable
        } else {
            data.items.append(ShoppingItem(id: current.sourceItemID,
                                           productID: current.productID,
                                           quantity: current.quantity, addedAt: .now,
                                           listID: current.listID, isUrgent: current.wasUrgent))
            data.items[data.items.count - 1].manualOrder = current.originalOrder
            data.items[data.items.count - 1].photoData = current.photoData
            data.items[data.items.count - 1].note = current.note
            data.items[data.items.count - 1].photoFilename = current.photoFilename
            data.items[data.items.count - 1].unit = current.unit
            data.items[data.items.count - 1].sectionName = current.sectionName
            data.items[data.items.count - 1].shoppingPlace = current.shoppingPlace
            data.items[data.items.count - 1].clarification = current.clarification
            data.items[data.items.count - 1].unavailable = current.unavailable
        }
        updateUsualQuantity(for: current.productID)
        persist()
    }

    func deferSuggestion(_ suggestion: Suggestion) {
        guard canGenerateRecommendations(for: selectedListID),
              suggestions.contains(where: { $0.id == suggestion.id }) else { return }
        data.deferrals.removeAll { $0.productID == suggestion.id && $0.listID == selectedListID }
        let now = Date.now
        var deferral = Deferral(productID: suggestion.id, until: now.addingTimeInterval(3 * 86400), listID: selectedListID)
        deferral.origin = .proposal
        deferral.recordedAt = now
        data.deferrals.append(deferral)
        persist()
    }

    var suggestions: [Suggestion] {
        guard currentList.decisionRecommendations == true else { return [] }
        let now = Date.now
        let context = GroceryDecisionContext(data: data, listID: selectedListID, now: now)
        guard let batch = GroceryDecisionService.shared.cachedBatch(in: data, listID: selectedListID,
            context: context, now: now) else { return [] }
        return context.suggestions(from: batch, in: data)
    }

    private static func normalize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    private func updateUsualQuantity(for productID: UUID) {
        guard let index = data.products.firstIndex(where: { $0.id == productID }) else { return }
        data.products[index].usualQuantity = data.purchases
            .filter { $0.productID == productID }
            .max(by: { $0.purchasedAt < $1.purchasedAt })?.quantity ?? 1
    }

    func applyDraftData(_ updated: ShoppingData) -> Bool {
        guard !loadFailed else { return false }
        data = updated
        persist()
        return storageError == nil
    }

    func updatePlace(of item: ShoppingItem, to value: String) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        let place = value.trimmingCharacters(in: .whitespacesAndNewlines)
        data.items[index].shoppingPlace = place.isEmpty ? nil : place
        persist()
    }

    func persist() {
        guard !loadFailed else { return }
        recordLocalChanges()
        lastJournaledData = data
        saveLocal()
        cloudSync.schedule()
        ProductDecisionService.shared.schedule(store: self)
        GroceryDecisionService.shared.schedule(store: self)
    }

    private func recordLocalChanges(at date: Date = .now, source: HouseholdObservation.Source? = nil) {
        data.observe(from: lastJournaledData, at: date, source: source ?? observationSource)
        syncJournal.recordChanges(from: lastJournaledData, to: data, at: date)
        if var bindings = syncJournal.sharedLists {
            for index in bindings.indices { bindings[index].includeRecords(in: data) }
            syncJournal.sharedLists = bindings
        }
    }

    func recordLearningLink(from source: Product, to target: Product, listID: UUID,
                            decision: ProductDecisionService.Decision) {
        guard data.lists.contains(where: { $0.id == listID }), source.id != target.id,
              let index = data.products.firstIndex(where: { $0.id == source.id }),
              let currentTarget = product(for: target.id),
              data.products[index].name == source.name, currentTarget.name == target.name,
              data.products[index].preferredUnit == source.preferredUnit,
              currentTarget.preferredUnit == target.preferredUnit,
              source.preferredUnit == target.preferredUnit else { return }
        var links = data.products[index].learningLinks ?? []
        let alreadyLearned = links.contains { $0.listID == listID && $0.targetID == target.id &&
            $0.sourceName == source.name && $0.targetName == target.name &&
            $0.sourceUnit == source.preferredUnit && $0.targetUnit == target.preferredUnit }
        if !alreadyLearned {
            links.removeAll { $0.listID == listID && $0.targetID == target.id }
            links.append(ProductLearningLink(listID: listID, targetID: target.id, sourceName: source.name,
                targetName: target.name, sourceUnit: source.preferredUnit, targetUnit: target.preferredUnit,
                model: decision.model, policyVersion: decision.policyVersion,
                probability: decision.probability, confidence: decision.confidence, createdAt: .now))
            data.products[index].learningLinks = links
        }
        let refined = voiceWritableLists.contains { $0.id == listID } &&
            data.refineVoiceAisle(for: source.id, listID: listID)
        if !alreadyLearned || refined { persist() }
    }

    func approveSections(_ decisions: [GrocerySectionDecision]) -> Bool {
        let listID = selectedListID
        guard canEditIdentity(in: listID),
              GrocerySectionDecision.apply(decisions, listID: listID, to: &data) else { return false }
        persist()
        return storageError == nil
    }

    func approveRoute(_ decision: GroceryRouteDecision) -> Bool {
        guard canEditIdentity(in: decision.listID), decision.apply(to: &data) else { return false }
        persist()
        return storageError == nil
    }

    func approveConsolidation(_ decision: GroceryConsolidation) -> Bool {
        guard canEditIdentity(in: decision.first.listID),
              !sharedLists.contains(where: { $0.listID == decision.first.listID }),
              decision.apply(to: &data) else { return false }
        persist()
        return storageError == nil
    }

    func undoConsolidation(_ decision: GroceryConsolidation) -> Bool {
        guard canEditIdentity(in: decision.first.listID), decision.undo(in: &data) else { return false }
        persist()
        return storageError == nil
    }

    func approveIdentity(_ review: ProductLearning.Review) -> Bool {
        guard canEditIdentity(in: review.link.listID),
              ProductLearning.apply(review, to: &data) else { return false }
        persist()
        return storageError == nil
    }

    func undoIdentity(_ link: ProductLearningLink, sourceID: UUID) -> Bool {
        guard canEditIdentity(in: link.listID),
              ProductLearning.undo(link, sourceID: sourceID, in: &data) else { return false }
        persist()
        return storageError == nil
    }

    private func canEditIdentity(in listID: UUID) -> Bool {
        guard selectedListID == listID, storageError == nil, canGenerateRecommendations(for: listID)
        else { return false }
        return GroceryCapture.writableLists(in: data, bindings: sharedLists).contains { $0.id == listID }
    }

    func resetProductLearning() {
        for index in data.products.indices { data.products[index].learningLinks = nil }
        persist()
    }

    @discardableResult
    private func saveLocal() -> Bool {
        guard !loadFailed else { return false }
        var snapshotSaved = false
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(data).write(to: fileURL, options: .atomic)
            snapshotSaved = true
            try JSONEncoder().encode(syncJournal).write(to: journalURL, options: .atomic)
            storageError = nil
        } catch {
            storageError = "השינויים עדיין לא נשמרו במכשיר. נסה שוב."
        }
        if snapshotSaved {
            publishWidgetSnapshot()
            refreshBadge()
            PhoneWatchBridge.shared.publish(watchSnapshot())
        }
        return snapshotSaved
    }

    private func publishWidgetSnapshot() {
        guard !loadFailed else { return }
        let snapshots = data.lists.map { list in
            let positions = ShoppingRouteOrder.positions(from: data.purchases.filter { $0.listID == list.id })
            let rows = data.items.filter { $0.listID == list.id }
                .sorted {
                    switch ($0.manualOrder, $1.manualOrder) {
                    case let (a?, b?) where a != b: return a < b
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default: break
                    }
                    switch (positions[$0.productID], positions[$1.productID]) {
                    case let (a?, b?) where a != b: return a < b
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default:
                        if $0.addedAt != $1.addedAt { return $0.addedAt < $1.addedAt }
                        return $0.id.uuidString < $1.id.uuidString
                    }
                }
                .map { item in
                    GroceryWidgetSnapshot.Row(
                        id: item.id,
                        name: data.products.first(where: { $0.id == item.productID })?.name ?? "מוצר",
                        quantity: item.quantity, unit: item.unit)
                }
            return GroceryWidgetSnapshot(
                listID: list.id, title: list.name, tintName: list.tintName,
                total: rows.count, rows: rows, symbolName: list.symbolName)
        }
        GroceryWidgetBridge.publishAll(snapshots)
        if let selected = snapshots.first(where: { $0.listID == selectedListID }) {
            GroceryWidgetBridge.publish(selected)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "GroceryWidgets")
    }

    func watchSnapshot(acknowledging commands: [WatchPurchaseCommand] = []) -> WatchShoppingSnapshot {
        WatchShoppingSnapshot(date: .now, selectedListID: selectedListID,
            lists: data.lists.map { list in
                let active = orderedItems(in: list.id)
                let proposals = data.proposals(in: list.id)
                let recent = data.purchases.filter { $0.listID == list.id }
                    .sorted { $0.purchasedAt > $1.purchasedAt }.prefix(20)
                var rows = active.map { item in
                    WatchShoppingSnapshot.Row(id: item.id,
                        name: product(for: item.productID)?.name ?? "מוצר",
                        quantity: item.quantity, unit: item.unit,
                        section: section(for: item), note: item.note, purchased: false,
                        isUrgent: item.isUrgent)
                }
                rows += proposals.map { proposal in
                    let item = proposal.item
                    return WatchShoppingSnapshot.Row(id: item.id, name: proposal.suggestion.product.name,
                        quantity: item.quantity, unit: item.unit, section: section(for: item),
                        note: nil, purchased: false, proposedProduct: item.productID)
                }
                rows += recent.filter { purchase in !active.contains { $0.id == purchase.sourceItemID } }.map { purchase in
                    WatchShoppingSnapshot.Row(id: purchase.sourceItemID,
                        name: product(for: purchase.productID)?.name ?? "מוצר",
                        quantity: purchase.quantity, unit: purchase.unit,
                        section: purchase.sectionName ?? "אחר", note: purchase.note, purchased: true,
                        isUrgent: purchase.wasUrgent)
                }
                var sections = list.sections
                for row in rows where !sections.contains(row.section) { sections.append(row.section) }
                return WatchShoppingSnapshot.List(id: list.id, name: list.name,
                    tint: list.tintName, sections: sections, rows: rows)
            }, receipts: Array(Set(data.watchReceipts.suffix(256)).union(
                commands.filter { data.watchReceipts.contains($0.id) }.map(\.id))))
    }

    func applyWatchCommands(_ commands: [WatchPurchaseCommand]) {
        guard !loadFailed else { return }
        observationSource = .watch
        defer { observationSource = .app }
        for command in commands where !data.watchReceipts.contains(command.id) {
            // The receipt and domain mutation are saved in the same shopping.json write.
            data.watchReceipts.append(command.id)
            guard canGenerateRecommendations(for: command.listID) else { persist(); continue }
            if let item = data.offlineProposal(for: command) {
                if command.dismissed == true { recordRemoval(item, origin: .watchProposal); persist(); continue }
                if command.purchased { data.items.append(item) }
            }
            if command.dismissed == true { persist(); continue }
            if command.purchased,
               let item = data.items.first(where: { $0.id == command.itemID && $0.listID == command.listID }) {
                buy(item, at: min(command.date, .now))
            } else if !command.purchased,
                      let purchase = data.purchases.first(where: {
                          $0.sourceItemID == command.itemID && $0.listID == command.listID
                      }) {
                undo(purchase)
            } else { persist() }
        }
        // Retry failed local writes before acknowledging delivery.
        saveLocal()
    }

    func refreshBadge() {
        ShoppingBadge.shared.update(data: data, selectedListID: selectedListID)
    }

    func retryLocalSave() { saveLocal() }

    func saveSyncMetadata() { saveLocal() }
    func updateSyncStatus(_ status: PersonalCloudSync.Status) { syncStatus = status }

    func mergeRemote(_ revisions: [SyncRevision]) {
        guard !loadFailed else { return }
        let before = data
        var changed = false
        for revision in revisions {
            changed = syncJournal.merge(revision, into: &data) || changed
        }
        guard changed else { return }
        data.observe(from: before, at: .now, source: .sync)
        lastJournaledData = data
        if !data.lists.contains(where: { $0.id == selectedListID }) {
            selectedListID = data.lists.first?.id ?? ShoppingList.defaultID
        }
        saveLocal()
        if storageError == nil && ClarificationNotifications.enabled {
            let notices = ClarificationNotice.changes(from: before, to: data,
                sharedListIDs: Set(sharedLists.map(\.listID)))
            ClarificationNotifications.enqueue(notices, products: data.products, items: data.items)
        }
        ProductDecisionService.shared.schedule(store: self)
        GroceryDecisionService.shared.schedule(store: self)
    }
}







extension ShoppingStore {
    func canGenerateRecommendations(for listID: UUID) -> Bool {
        !loadFailed && syncStatus != .accountChanged && data.lists.contains { $0.id == listID }
            && !sharedLists.contains { $0.listID == listID && $0.canWrite == false }
    }

    func enableDecisionRecommendations() {
        guard let index = data.lists.firstIndex(where: { $0.id == selectedListID }) else { return }
        data.lists[index].decisionRecommendations = true
        persist()
    }

    func saveDecisionBatch(_ batch: GroceryDecisionBatch) -> Bool {
        guard canGenerateRecommendations(for: batch.listID) else { return false }
        data.decisionBatches.removeAll { $0.listID == batch.listID }
        data.decisionBatches.append(batch)
        observationSource = .system
        defer { observationSource = .app }
        persist()
        return storageError == nil
    }

    func clearDecisionBatches(sponsorID: String) {
        data.decisionBatches.removeAll { $0.sponsorID == sponsorID }
        persist()
    }

}
