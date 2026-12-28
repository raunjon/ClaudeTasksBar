import SwiftUI

/// How a session is drawn; mirrors `PanelLook` in the Mac app's FloatingPanel.swift.
/// `finished` is an idle session whose turn ended under 15 minutes ago.
enum Look: Int, CaseIterable, Hashable {
    case waiting, busy, finished, idle

    static let finishedWindow: TimeInterval = 15 * 60

    init(_ session: Session, now: Date) {
        switch session.state {
        case .waiting: self = .waiting
        case .busy: self = .busy
        case .idle:
            let recent = session.statusSince.map { now.timeIntervalSince($0) < Self.finishedWindow } ?? false
            self = recent ? .finished : .idle
        }
    }

    var tint: Color {
        switch self {
        case .waiting: return Color(red: 1.0, green: 0.62, blue: 0.25)
        case .busy: return Color(red: 0.30, green: 0.90, blue: 0.60)
        case .finished: return Color(red: 0.42, green: 0.70, blue: 1.0)
        case .idle: return Color.gray
        }
    }

    var title: String {
        switch self {
        case .waiting: return "Needs you"
        case .busy: return "Working"
        case .finished: return "Just finished"
        case .idle: return "Idle"
        }
    }

    var shortTitle: String {
        switch self {
        case .waiting: return "need you"
        case .busy: return "working"
        case .finished: return "finished"
        case .idle: return "idle"
        }
    }
}

extension Snapshot {
    /// Sessions in display order (needs you, working, just finished, idle), each with its look.
    func ordered(now: Date) -> [(session: Session, look: Look)] {
        Session.sorted(sessions)
            .map { ($0, Look($0, now: now)) }
            .sorted { $0.look.rawValue < $1.look.rawValue }   // stable: keeps recency within a look
    }

    func sessions(_ look: Look, now: Date) -> [Session] {
        Session.sorted(sessions).filter { Look($0, now: now) == look }
    }

    func count(_ look: Look, now: Date) -> Int { sessions.filter { Look($0, now: now) == look }.count }

    /// When the next "just finished" session fades to idle, so the widget can redraw then.
    func nextLookChange(after now: Date) -> Date? {
        sessions.compactMap { s -> Date? in
            guard s.state == .idle, let since = s.statusSince else { return nil }
            let end = since.addingTimeInterval(Look.finishedWindow)
            return end > now ? end : nil
        }.min()
    }

    static let demo: Snapshot = {
        let ms = Date().timeIntervalSince1970 * 1000
        return Snapshot(sessions: [
            Session(pid: 1, sessionId: "a", cwd: "/p/api", name: "Fix login bug", status: "waiting", entrypoint: nil,
                    startedAt: nil, statusUpdatedAt: ms - 120_000, bridgeSessionId: "session_demo1"),
            Session(pid: 2, sessionId: "b", cwd: "/p/web", name: "Add dark mode", status: "busy", entrypoint: "cli",
                    startedAt: nil, statusUpdatedAt: ms - 40_000),
            Session(pid: 3, sessionId: "c", cwd: "/p/app", name: "Refactor store", status: "busy", entrypoint: nil,
                    startedAt: nil, statusUpdatedAt: ms - 300_000, bridgeSessionId: "session_demo3"),
            Session(pid: 4, sessionId: "d", cwd: "/p/docs", name: "Write README", status: "idle", entrypoint: nil,
                    startedAt: nil, statusUpdatedAt: ms - 240_000),
            Session(pid: 5, sessionId: "e", cwd: "/p/infra", name: "Bump deps", status: "idle", entrypoint: nil,
                    startedAt: nil, statusUpdatedAt: ms - 7_200_000),
        ], updatedAt: Date())
    }()
}

/// "now", "4m", "2h", "3d" (same as the Mac panel).
func shortAge(_ date: Date, now: Date) -> String {
    let s = max(0, now.timeIntervalSince(date))
    switch s {
    case ..<60: return "now"
    case ..<3600: return "\(Int(s / 60))m"
    case ..<86400: return "\(Int(s / 3600))h"
    default: return "\(Int(s / 86400))d"
    }
}

/// Opens the iPhone app (rows without a claude.ai link, and the widget's background).
let appURL = URL(string: "claudetasks://open")!
