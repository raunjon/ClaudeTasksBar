import SwiftUI
import UIKit
import CloudKit
import WidgetKit

@main
struct ClaudeTasksApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .onOpenURL { model.handle($0) }
                .onChange(of: phase) { _, phase in
                    if phase == .active { Task { await model.refresh() } }
                }
        }
    }
}

/// Silent pushes from the CloudKit subscription: fetch, then redraw the widget.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completion: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            let changed = await Model.shared.refresh()
            completion(changed ? .newData : .noData)
        }
    }
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    @Published private(set) var snapshot: Snapshot? = SnapshotStore.load()
    @Published private(set) var error: String?
    @Published private(set) var isLoading = false
    private var timer: Timer?

    private init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            snapshot = .demo
            SnapshotStore.save(.demo)
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        #endif
        // CloudKit pushes can be slow or dropped, so also poll while the app is on screen.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in
                if UIApplication.shared.applicationState == .active { await Model.shared.refresh() }
            }
        }
        Task { await subscribeOnce() }
    }

    private var isDemo: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-demo")
        #else
        return false
        #endif
    }

    /// Returns whether the list changed.
    @discardableResult
    func refresh() async -> Bool {
        guard !isDemo, !isLoading else { return false }
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await SnapshotStore.refresh()
            error = fresh == nil ? "Nothing from your Mac yet. Turn on iPhone sync in Claude Tasks on the Mac." : nil
            let changed = fresh?.sessions != snapshot?.sessions || fresh?.updatedAt != snapshot?.updatedAt
            if let fresh, changed {
                snapshot = fresh
                WidgetCenter.shared.reloadAllTimelines()
            }
            return changed
        } catch {
            self.error = Self.describe(error)
            return false
        }
    }

    /// Opens a session link: claude.ai links go to Safari or the Claude app; ours just show the app.
    func handle(_ url: URL) {
        guard url.scheme == "https" else { return }
        UIApplication.shared.open(url)
    }

    /// Asks CloudKit to push (silently) whenever the Mac writes. Once per install is enough.
    private func subscribeOnce() async {
        let key = "subscribed.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let sub = CKDatabaseSubscription(subscriptionID: "claude-tasks-changes")
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        sub.notificationInfo = info
        do {
            _ = try await CloudSnapshot.database.modifySubscriptions(saving: [sub], deleting: [])
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            NSLog("ClaudeTasks: couldn't subscribe to iCloud changes: \(error)")
        }
    }

    private static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        switch ck.code {
        case .notAuthenticated: return "Sign in to iCloud in Settings to see your Mac's sessions."
        case .networkUnavailable, .networkFailure: return "Offline. Showing the last list."
        case .badContainer, .missingEntitlement, .permissionFailure:
            return "This build isn't set up for iCloud. See iOS/README.md."
        default: return ck.localizedDescription
        }
    }
}
