import BackgroundTasks
import SwiftUI

@main
struct ProbablyGroceriesApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @UIApplicationDelegateAdaptor(SharingAppDelegate.self) private var appDelegate
    @StateObject private var store = ShoppingStore.shared
    @StateObject private var invitations = ShareInvitationInbox.shared
    @State private var accepting = false
    @State private var invitationError: String?

    // Explicit test-only appearance avoids macOS defaults that iOS ignores.
    // Normal launches continue to follow the user's system appearance.
    private var testAppearance: ColorScheme? {
        guard ProcessInfo.processInfo.arguments.contains("-ui-testing") else { return nil }
        switch ProcessInfo.processInfo.environment["UITEST_APPEARANCE"] {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    private var usesHebrew: Bool {
        if ProcessInfo.processInfo.arguments.contains("-ui-testing") { return true }
        return Bundle.main.preferredLocalizations.first != "en"
    }

    private static let refreshID = "com.chaimalov.probablygroceries.refresh"

    private static func requestRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date.now.addingTimeInterval(3 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    init() {
        GroceryAppShortcuts.updateAppShortcutParameters()
        if ShoppingStore.shared.storageError == nil {
            PhoneWatchBridge.shared.publish(ShoppingStore.shared.watchSnapshot())
        }
    }

    var body: some Scene {
        WindowGroup {
            ShoppingView(store: store)
                .task { ProductDecisionService.shared.schedule(store: store); store.refreshBadge() }
                .task(id: store.sharedLists.map(\.listID)) {
                    await ClarificationNotifications.requestPermission(hasSharedLists: !store.sharedLists.isEmpty)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { ProductDecisionService.shared.schedule(store: store); store.refreshBadge() }
                    #if !targetEnvironment(simulator)
                    if phase == .background { Self.requestRefresh(); Task { await store.cloudSync.synchronize() } }
                    #endif
                }
                .preferredColorScheme(testAppearance)
                .environment(\.locale, Locale(identifier: usesHebrew ? "he_IL" : "en"))
                .environment(\.layoutDirection, usesHebrew ? .rightToLeft : .leftToRight)
                .onReceive(invitations.$generation) { _ in acceptPending() }
                .onOpenURL { url in
                    guard url.scheme == "probablygroceries" else { return }
                    let parts = url.pathComponents.filter { $0 != "/" }
                    if url.host == "list", let id = parts.first.flatMap(UUID.init(uuidString:)) {
                        store.widgetNavigation = ShoppingStore.WidgetNavigation(listID: id, openListOnly: true)
                    }
                    if url.host == "edit", let id = parts.first.flatMap(UUID.init(uuidString:)),
                       let item = store.data.items.first(where: { $0.id == id }) {
                        store.widgetNavigation = ShoppingStore.WidgetNavigation(itemID: id, listID: item.listID)
                    }
                    if url.host == "add" {
                        store.widgetNavigation = ShoppingStore.WidgetNavigation(listID: parts.first.flatMap(UUID.init(uuidString:)))
                    }
                }
                .alert("לא ניתן להצטרף כרגע", isPresented: Binding(
                    get: { invitationError != nil },
                    set: { if !$0 { invitationError = nil } })) {
                    Button("ניסיון נוסף") { invitations.retry() }
                    Button("מאוחר יותר", role: .cancel) {}
                } message: { Text(invitationError ?? "") }
        }
        .backgroundTask(.appRefresh(Self.refreshID)) {
            await Self.requestRefresh()
            await GroceryDecisionService.shared.refreshInBackground(store: ShoppingStore.shared)
        }
    }

    private func acceptPending() {
        guard !accepting, !invitations.pending.isEmpty else { return }
        accepting = true
        Task {
            defer { accepting = false }
            while let metadata = invitations.pending.first {
                do {
                    try await store.cloudSync.accept(metadata)
                    invitations.removeFirst()
                } catch { invitationError = error.localizedDescription; break }
            }
        }
    }
}


