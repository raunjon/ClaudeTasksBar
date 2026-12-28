import WidgetKit
import SwiftUI

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?   // nil until the Mac has uploaded one
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .demo) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, snapshot: context.isPreview ? .demo : SnapshotStore.load()))
    }

    /// Fetches from iCloud itself (the app may not have run lately), falling back to the cached copy.
    /// Adds an entry for each moment a "just finished" session fades to idle.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            var snapshot = SnapshotStore.load()
            if let fresh = try? await SnapshotStore.refresh(timeout: 10) { snapshot = fresh }
            let now = Date()
            var dates = [now]
            var cursor = now
            while let next = snapshot?.nextLookChange(after: cursor), dates.count < 12 {
                dates.append(next.addingTimeInterval(1))
                cursor = next.addingTimeInterval(1)
            }
            let entries = dates.map { Entry(date: $0, snapshot: snapshot) }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
        }
    }
}

@main
struct ClaudeTasksWidgets: WidgetBundle {
    var body: some Widget { ClaudeTasksWidget() }
}

struct ClaudeTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClaudeTasks", provider: Provider()) { entry in
            WidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                // Background taps: the first session that needs you, else the app.
                .widgetURL(entry.snapshot?.sessions(.waiting, now: entry.date).first?.webURL ?? appURL)
        }
        .configurationDisplayName("Claude Tasks")
        .description("Claude Code sessions on your Mac that need you or are working.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct WidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snap = entry.snapshot {
            switch family {
            case .systemSmall: SmallView(snap: snap, now: entry.date)
            case .systemMedium: ListView(snap: snap, now: entry.date, limit: 3)
            case .systemLarge: ListView(snap: snap, now: entry.date, limit: 8)
            case .accessoryCircular: CircularView(snap: snap, now: entry.date)
            case .accessoryInline: Text(inlineSummary(snap, now: entry.date))
            default: RectangularView(snap: snap, now: entry.date)
            }
        } else {
            switch family {
            case .accessoryCircular, .accessoryInline, .accessoryRectangular:
                Image(systemName: "laptopcomputer.and.iphone")
            default:
                VStack(spacing: 6) {
                    Image(systemName: "laptopcomputer.and.iphone").font(.title2)
                    Text("Turn on iPhone sync in Claude Tasks on your Mac")
                        .font(.caption).multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
            }
        }
    }
}

func inlineSummary(_ snap: Snapshot, now: Date) -> String {
    let w = snap.count(.waiting, now: now), b = snap.count(.busy, now: now)
    if w == 0 && b == 0 { return "Claude: all quiet" }
    return [w > 0 ? "\(w) need you" : nil, b > 0 ? "\(b) working" : nil].compactMap { $0 }.joined(separator: " · ")
}

// MARK: Home Screen

struct SmallView: View {
    let snap: Snapshot
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Claude", systemImage: "sparkle").font(.caption.weight(.semibold))
            Spacer(minLength: 0)
            ForEach(Look.allCases, id: \.self) { look in
                let n = snap.count(look, now: now)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(n)").font(.headline.monospacedDigit())
                        .foregroundStyle(n > 0 && look != .idle ? look.tint : .secondary)
                        .frame(minWidth: 18, alignment: .leading)
                    Text(look.shortTitle).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ListView: View {
    let snap: Snapshot
    let now: Date
    let limit: Int

    var body: some View {
        let all = snap.ordered(now: now)
        let shown = Array(all.prefix(limit))
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ForEach([Look.waiting, .busy, .finished], id: \.self) { look in
                    let n = snap.count(look, now: now)
                    HStack(spacing: 3) {
                        Text("\(n)").font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(n > 0 ? look.tint : .secondary)
                        Text(look.shortTitle).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let updated = snap.updatedAt {
                    Text(shortAge(updated, now: now)).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Divider()
            if shown.isEmpty {
                Text("No sessions running").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(shown, id: \.session.id) { item in
                Link(destination: item.session.webURL ?? appURL) { row(item.session, item.look) }
            }
            if all.count > shown.count {
                Text("+\(all.count - shown.count) more").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ s: Session, _ look: Look) -> some View {
        HStack(spacing: 6) {
            Circle().fill(look.tint).frame(width: 6, height: 6)
            Text(s.title).font(.caption).lineLimit(1)
                .foregroundStyle(look == .idle ? .secondary : .primary)
            Spacer(minLength: 4)
            if let since = s.statusSince {
                Text(shortAge(since, now: now)).font(.caption2.monospacedDigit())
                    .foregroundStyle(look == .idle ? .secondary : look.tint)
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: Lock Screen

struct RectangularView: View {
    let snap: Snapshot
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("Claude", systemImage: "sparkle").font(.headline).widgetAccentable()
            HStack(spacing: 10) {
                count(.waiting)
                count(.busy)
                count(.finished)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func count(_ look: Look) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(snap.count(look, now: now))").font(.body.weight(.semibold).monospacedDigit())
            Text(look.shortTitle).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct CircularView: View {
    let snap: Snapshot
    let now: Date

    var body: some View {
        let w = snap.count(.waiting, now: now), b = snap.count(.busy, now: now)
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text("\(w > 0 ? w : b)").font(.title3.weight(.semibold).monospacedDigit())
                Image(systemName: w > 0 ? "exclamationmark.bubble" : "sparkle").font(.caption2)
            }
        }
    }
}
