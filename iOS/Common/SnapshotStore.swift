import Foundation

/// The last snapshot fetched from iCloud, kept in the App Group container so the app and the
/// widget see the same copy (and the widget has something to show when offline).
enum SnapshotStore {
    static let appGroup = "group.local.claudetasksbar"

    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("snapshot.json")
    }

    static func load() -> Snapshot? {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    static func save(_ snapshot: Snapshot) {
        guard let url else { return }
        try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }

    /// Fetches from the private CloudKit database and caches the result.
    /// Returns nil when the Mac hasn't uploaded anything yet.
    static func refresh(timeout: TimeInterval = 15) async throws -> Snapshot? {
        let snapshot = try await withTimeout(timeout) { try await CloudSnapshot.fetch() }
        if let snapshot { save(snapshot) }
        return snapshot
    }
}

struct TimeoutError: LocalizedError {
    var errorDescription: String? { "iCloud took too long to answer" }
}

func withTimeout<T>(_ seconds: TimeInterval, _ body: @escaping () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await body() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw TimeoutError()
        }
        let first = try await group.next()!
        group.cancelAll()
        return first
    }
}
