import Foundation

/// One Claude Code session, read from ~/.claude/sessions/<pid>.json.
public struct Session: Identifiable, Codable, Hashable {
    public let pid: Int32
    public let sessionId: String
    public let cwd: String
    public let name: String?
    public let status: String?
    public let entrypoint: String?
    public let startedAt: Double?
    public let statusUpdatedAt: Double?
    /// The desktop app's own id for the session ("local_…"); absent for terminal sessions.
    public let hostSessionId: String?
    /// The claude.ai id for the session ("session_…"), used for the web/iPhone link; may be absent.
    public let bridgeSessionId: String?

    public init(pid: Int32, sessionId: String, cwd: String, name: String?, status: String?,
                entrypoint: String?, startedAt: Double?, statusUpdatedAt: Double?, hostSessionId: String? = nil,
                bridgeSessionId: String? = nil) {
        self.pid = pid; self.sessionId = sessionId; self.cwd = cwd; self.name = name; self.status = status
        self.entrypoint = entrypoint; self.startedAt = startedAt; self.statusUpdatedAt = statusUpdatedAt
        self.hostSessionId = hostSessionId; self.bridgeSessionId = bridgeSessionId
    }

    public var id: String { sessionId }

    /// Opens this chat in the Claude desktop app.
    public var claudeURL: URL? { hostSessionId.flatMap(Self.claudeURL(hostSessionId:)) }

    /// The desktop app only accepts ids shaped like "local_…"; anything else gets nil.
    public static func claudeURL(hostSessionId id: String) -> URL? {
        guard id.range(of: #"^local_[A-Za-z0-9-]{1,64}$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "claude://code/continue?session=\(id)")
    }

    /// Link the widget uses; the menu bar app receives it and forwards to `claudeURL`.
    public var widgetURL: URL? {
        hostSessionId.flatMap { URL(string: "claudetasks://session/\($0)") }
    }

    /// Opens this session on claude.ai (or in the Claude iPhone app, if it claims the link).
    public var webURL: URL? { bridgeSessionId.flatMap(Self.webURL(bridgeSessionId:)) }

    /// Only ids shaped like "session_…" become links; anything else gets nil.
    public static func webURL(bridgeSessionId id: String) -> URL? {
        guard id.range(of: #"^session_[A-Za-z0-9]{1,64}$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "https://claude.ai/code/\(id)")
    }

    /// Claude's own "Sessions waiting for you" view.
    public static let needsInputURL = URL(string: "claude://code/needs-input")!

    public enum State: Int, Comparable {
        case waiting = 0, busy = 1, idle = 2
        public static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }
    }

    public var state: State {
        switch status {
        case "busy": return .busy
        case "waiting": return .waiting
        default: return .idle
        }
    }

    public var title: String { name?.isEmpty == false ? name! : folder }
    public var folder: String { (cwd as NSString).lastPathComponent }

    public var statusSince: Date? {
        (statusUpdatedAt ?? startedAt).map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    /// Needs-you first, then working, then idle; most recently changed first within each.
    public static func sorted(_ sessions: [Session]) -> [Session] {
        sessions.sorted { ($0.state, $1.statusSince ?? .distantPast) < ($1.state, $0.statusSince ?? .distantPast) }
    }
}

/// What the menu bar app hands the widget. The widget is sandboxed and can't check
/// which session processes are still alive, so the app writes the filtered list here.
public struct Snapshot: Codable {
    public var sessions: [Session]
    /// When the Mac app uploaded this copy to iCloud; nil in the local file the Mac widget reads.
    public var updatedAt: Date?

    public init(sessions: [Session], updatedAt: Date? = nil) { self.sessions = sessions; self.updatedAt = updatedAt }

    public var waiting: [Session] { sessions.filter { $0.state == .waiting } }
    public var busy: [Session] { sessions.filter { $0.state == .busy } }
    public var idle: [Session] { sessions.filter { $0.state == .idle } }

    /// ~/Library/Application Support/ClaudeTasksBar/snapshot.json, resolved against the real
    /// home folder (inside the widget's sandbox, NSHomeDirectory() points at its container).
    public static var url: URL {
        let home = String(cString: getpwuid(getuid()).pointee.pw_dir)
        return URL(fileURLWithPath: home)
            .appendingPathComponent("Library/Application Support/ClaudeTasksBar/snapshot.json")
    }

    public static func load() -> Snapshot? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    public func save() throws {
        try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
    }
}
