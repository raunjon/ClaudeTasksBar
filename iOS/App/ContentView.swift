import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: Model
    @State private var now = Date()
    @State private var showIdle = false
    private let tick = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            List {
                if let snap = model.snapshot {
                    summary(snap)
                    ForEach([Look.waiting, .busy, .finished], id: \.self) { look in
                        let rows = snap.sessions(look, now: now)
                        if !rows.isEmpty {
                            Section { ForEach(rows) { SessionRow(session: $0, look: look, now: now) } }
                                header: { SectionHeader(look: look, count: rows.count) }
                        }
                    }
                    let idle = snap.sessions(.idle, now: now)
                    if !idle.isEmpty {
                        Section(isExpanded: $showIdle) {
                            ForEach(idle) { SessionRow(session: $0, look: .idle, now: now) }
                        } header: {
                            SectionHeader(look: .idle, count: idle.count)
                        }
                    }
                } else if !model.isLoading {
                    ContentUnavailableView("No sessions yet", systemImage: "laptopcomputer.and.iphone",
                                           description: Text(model.error ?? "Waiting for your Mac…"))
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Claude")
            .refreshable { await model.refresh() }
            .overlay { if model.isLoading && model.snapshot == nil { ProgressView() } }
            .onReceive(tick) { now = $0 }
        }
    }

    @ViewBuilder
    private func summary(_ snap: Snapshot) -> some View {
        Section {
            HStack(spacing: 18) {
                ForEach(Look.allCases, id: \.self) { look in
                    let n = snap.count(look, now: now)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(n)").font(.title2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(n > 0 && look != .idle ? look.tint : .secondary)
                        Text(look.shortTitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                if let updated = snap.updatedAt {
                    Text("From your Mac \(shortAge(updated, now: now) == "now" ? "just now" : "\(shortAge(updated, now: now)) ago")")
                }
                if let error = model.error { Text(error).foregroundStyle(.orange) }
            }
        }
    }
}

private struct SectionHeader: View {
    let look: Look
    let count: Int
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(look.tint).frame(width: 7, height: 7)
            Text(look.title)
            Text("\(count)").foregroundStyle(.secondary)
        }
        .font(.footnote.weight(.semibold))
    }
}

private struct SessionRow: View {
    let session: Session
    let look: Look
    let now: Date

    var body: some View {
        Button {
            if let url = session.webURL { UIApplication.shared.open(url) }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(look.tint).frame(width: 8, height: 8)
                    .shadow(color: look == .idle ? .clear : look.tint, radius: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title).font(.body.weight(.medium))
                        .foregroundStyle(look == .idle ? .secondary : .primary).lineLimit(1)
                    Text(session.entrypoint == "cli" ? "\(session.folder) · terminal" : session.folder)
                        .font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                }
                Spacer(minLength: 6)
                if let since = session.statusSince {
                    Text(shortAge(since, now: now))
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(look == .idle ? .secondary : look.tint)
                }
                if session.webURL != nil {
                    Image(systemName: "arrow.up.forward").font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Text(session.cwd)
            if let url = session.webURL { Link("Open on claude.ai", destination: url) }
        }
    }
}
