import WidgetKit
import SwiftUI
import Shared

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?   // nil when the menu bar app hasn't written one yet
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .preview) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, snapshot: context.isPreview ? .preview : Snapshot.load()))
    }

    // The menu bar app reloads the widget whenever sessions change; this is only a fallback.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = Entry(date: .now, snapshot: Snapshot.load())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

@main
struct ClaudeTasksWidgets: WidgetBundle {
    var body: some Widget { ClaudeTasksWidget() }
}

struct ClaudeTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClaudeTasks", provider: Provider()) { entry in
            // Rows in the medium/large sizes link to their own chat; anywhere else opens the
            // first session waiting on you, or Claude's waiting list when there's none.
            WidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(entry.snapshot?.waiting.first?.widgetURL ?? URL(string: "claudetasks://needs-input"))
        }
        .configurationDisplayName("Claude Tasks")
        .description("Claude Code sessions that are working or waiting on you.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct WidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snap = entry.snapshot {
            switch family {
            case .systemSmall: SmallView(snap: snap)
            default: ListView(snap: snap, limit: family == .systemLarge ? 9 : 3)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "menubar.rectangle").font(.title2)
                Text("Open Claude Tasks in the menu bar to start").font(.caption).multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
        }
    }
}

private extension Session.State {
    var color: Color {
        switch self {
        case .waiting: return .orange
        case .busy: return .green
        case .idle: return .secondary
        }
    }
}

struct Counts: View {
    let snap: Snapshot

    var body: some View {
        HStack(spacing: 14) {
            count(snap.waiting.count, "Needs you", .orange)
            count(snap.busy.count, "Working", .green)
            count(snap.idle.count, "Idle", .secondary)
        }
    }

    private func count(_ n: Int, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.title2.weight(.semibold)).foregroundStyle(n > 0 ? color : .secondary)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct SmallView: View {
    let snap: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Claude", systemImage: "sparkles").font(.caption.weight(.semibold))
            Spacer(minLength: 0)
            row(snap.waiting.count, "need you", .orange)
            row(snap.busy.count, "working", .green)
            row(snap.idle.count, "idle", .secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ n: Int, _ label: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(n)").font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(n > 0 ? color : .secondary)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ListView: View {
    let snap: Snapshot
    let limit: Int

    var body: some View {
        // Idle sessions only fill space left over after the active ones.
        let shown = Array(snap.sessions.prefix(limit))
        VStack(alignment: .leading, spacing: 6) {
            Counts(snap: snap)
            Divider()
            if shown.isEmpty {
                Text("No sessions running").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(shown) { s in
                if let url = s.widgetURL {
                    Link(destination: url) { row(s) }
                } else {
                    row(s)
                }
            }
            if snap.sessions.count > shown.count {
                Text("+\(snap.sessions.count - shown.count) more").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ s: Session) -> some View {
        HStack(spacing: 6) {
            Circle().fill(s.state.color).frame(width: 6, height: 6)
            Text(s.title).font(.caption).lineLimit(1)
            Spacer(minLength: 4)
            if let since = s.statusSince, s.state != .idle {
                Text(since, style: .relative).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).frame(maxWidth: 70, alignment: .trailing)
            }
        }
        .contentShape(Rectangle())
    }
}

extension Snapshot {
    static let preview = Snapshot(sessions: [
        Session(pid: 1, sessionId: "a", cwd: "/p/api", name: "Fix login bug", status: "waiting", entrypoint: nil, startedAt: nil, statusUpdatedAt: Date.now.timeIntervalSince1970 * 1000 - 120_000),
        Session(pid: 2, sessionId: "b", cwd: "/p/web", name: "Add dark mode", status: "busy", entrypoint: nil, startedAt: nil, statusUpdatedAt: Date.now.timeIntervalSince1970 * 1000 - 40_000),
        Session(pid: 3, sessionId: "c", cwd: "/p/docs", name: "Write README", status: "idle", entrypoint: nil, startedAt: nil, statusUpdatedAt: nil),
    ])
}
