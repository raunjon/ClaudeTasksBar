import Foundation
import Darwin
import Shared
import WidgetKit

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []

    private let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/sessions")
    private var timer: Timer?
    private let cloud = CloudUploader()

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var waiting: [Session] { sessions.filter { $0.state == .waiting } }
    var busy: [Session] { sessions.filter { $0.state == .busy } }
    var idle: [Session] { sessions.filter { $0.state == .idle } }

    func refresh() {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        let latest = Session.sorted(files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Session.self, from: Data(contentsOf: $0)) }
            .filter { Self.isAlive($0.pid) })   // stale files from crashed sessions linger
        guard latest != sessions else { cloud.uploadIfStale(sessions); return }
        sessions = latest
        publishToWidget()
    }

    /// Only called on change, so the widget isn't asked to reload every 2 seconds.
    /// Also copies the list to iCloud for the iPhone app (a no-op without the iCloud entitlement).
    private func publishToWidget() {
        cloud.upload(sessions)
        do {
            try Snapshot(sessions: sessions).save()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            NSLog("ClaudeTasksBar: couldn't write widget snapshot: \(error)")
        }
    }

    private static func isAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}
