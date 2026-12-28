import Foundation
import Security
import CloudKit
import Shared

/// Copies the session list to the user's private iCloud for the iPhone app (see CloudSnapshot).
///
/// Does nothing unless the app is signed with the iCloud entitlement for our container: the
/// default ad-hoc build from build.sh isn't, and CloudKit would crash it, so we check first.
/// Uploads are coalesced: at most one in flight, and only the newest pending list is sent.
@MainActor
final class CloudUploader {
    static let isAvailable: Bool = {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(
                task, "com.apple.developer.icloud-container-identifiers" as CFString, nil),
              let ids = value as? [String]
        else { return false }
        return ids.contains(CloudSnapshot.containerID)
    }()

    /// Re-upload an unchanged list this often, so the iPhone can tell the Mac is still running.
    private static let heartbeat: TimeInterval = 10 * 60

    private var pending: [Session]?
    private var running = false
    private var lastAttempt = Date.distantPast

    init() {
        if !Self.isAvailable { NSLog("ClaudeTasksBar: no iCloud entitlement, iPhone sync is off") }
    }

    func upload(_ sessions: [Session]) {
        guard Self.isAvailable else { return }
        pending = sessions
        guard !running else { return }
        running = true
        Task { await drain() }
    }

    /// Called on every poll; uploads only when the heartbeat is due.
    func uploadIfStale(_ sessions: [Session]) {
        if Date().timeIntervalSince(lastAttempt) > Self.heartbeat { upload(sessions) }
    }

    private func drain() async {
        var retries = 0
        while let sessions = pending {
            pending = nil
            lastAttempt = Date()
            do {
                try await CloudSnapshot.upload(Snapshot(sessions: sessions, updatedAt: Date()))
                retries = 0
            } catch {
                NSLog("ClaudeTasksBar: iCloud upload failed: \(error)")
                // Transient errors: wait as told and try again, unless something newer is queued.
                if let delay = Self.retryDelay(error), retries < 3 {
                    retries += 1
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    if pending == nil { pending = sessions }
                }
            }
        }
        running = false
    }

    private static func retryDelay(_ error: Error) -> TimeInterval? {
        guard let ck = error as? CKError else { return nil }
        if let after = ck.retryAfterSeconds { return after }
        switch ck.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return 10
        default:
            return nil
        }
    }
}
