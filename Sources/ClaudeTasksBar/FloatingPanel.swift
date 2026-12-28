import SwiftUI
import AppKit
import QuartzCore
import Shared

/// A borderless, always-on-top glass panel listing the sessions. It floats above other windows
/// and follows you across Spaces, the way a sticky note does; toggled from the menu bar.
@MainActor
final class FloatingPanelController: NSObject, ObservableObject {
    @Published private(set) var isVisible = false
    @Published private(set) var isCollapsed = false
    @Published private(set) var isScratchOpen: Bool

    /// Sessions hidden from the panel ("Archive") or pushed out of "Just finished" ("Mark as idle").
    /// Each remembers the status time it was dismissed at, so the session comes back by itself
    /// once its status changes again (it starts working, or needs you).
    @Published private var archived: [String: Double]
    @Published private var markedIdle: [String: Double]

    private let store: SessionStore
    private let defaults = UserDefaults.standard
    private var panel: NSPanel?
    private var expandedHeight: CGFloat = 360
    static let headerHeight: CGFloat = 52
    static let scratchHeight: CGFloat = 130   // editor height = how far the window grows
    private static let minSize = NSSize(width: 260, height: 160)

    init(store: SessionStore) {
        self.store = store
        isScratchOpen = defaults.bool(forKey: "floatingScratchOpen")
        archived = defaults.dictionary(forKey: "floatingArchived") as? [String: Double] ?? [:]
        markedIdle = defaults.dictionary(forKey: "floatingMarkedIdle") as? [String: Double] ?? [:]
        super.init()
        if defaults.bool(forKey: "floatingVisible") { show() }
    }

    // MARK: Visibility

    func toggle() { isVisible ? hide() : show() }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.orderFrontRegardless()
        isVisible = true
        defaults.set(true, forKey: "floatingVisible")
    }

    func hide() {
        panel?.orderOut(nil)
        isVisible = false
        defaults.set(false, forKey: "floatingVisible")
    }

    /// Folds the panel down to its header, keeping the top edge where it is.
    func toggleCollapsed() {
        guard let panel else { return }
        if isCollapsed {
            panel.minSize = Self.minSize
            resize(panel, to: expandedHeight)
        } else {
            expandedHeight = panel.frame.height
            panel.minSize = NSSize(width: Self.minSize.width, height: Self.headerHeight)
            resize(panel, to: Self.headerHeight)
        }
        withAnimation(Self.swiftUICurve) { isCollapsed.toggle() }
    }

    /// Opens or closes the scratch pad, growing or shrinking the panel downward to make room.
    func toggleScratch() {
        guard let panel else { return }
        let delta = isScratchOpen ? -Self.scratchHeight : Self.scratchHeight
        resize(panel, to: max(Self.minSize.height, panel.frame.height + delta))
        // Same duration and curve as the window, so the pad grows exactly as fast as the window
        // does and the list above it stays still.
        withAnimation(Self.swiftUICurve) { isScratchOpen.toggle() }
        defaults.set(isScratchOpen, forKey: "floatingScratchOpen")
    }

    private static let duration = 0.24
    static let swiftUICurve = Animation.timingCurve(0.42, 0, 0.58, 1, duration: duration)

    private func resize(_ panel: NSPanel, to height: CGFloat) {
        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Self.duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)   // = (0.42, 0, 0.58, 1)
            panel.animator().setFrame(frame, display: true)
        }
    }

    // MARK: Archive / mark as idle

    private static func stamp(_ s: Session) -> Double { s.statusUpdatedAt ?? s.startedAt ?? 0 }

    func isArchived(_ s: Session) -> Bool { archived[s.sessionId] == Self.stamp(s) }
    func isMarkedIdle(_ s: Session) -> Bool { markedIdle[s.sessionId] == Self.stamp(s) }

    func archive(_ s: Session) { archive([s]) }

    func archive(_ sessions: [Session]) {
        for s in sessions { archived[s.sessionId] = Self.stamp(s) }
        save()
    }

    func markIdle(_ s: Session) {
        markedIdle[s.sessionId] = Self.stamp(s)
        save()
    }

    var archivedCount: Int { store.sessions.filter(isArchived).count }

    func unarchiveAll() {
        archived = [:]
        save()
    }

    /// Forgets dismissals for sessions that have ended, so the lists don't grow forever.
    func prune() {
        let live = Set(store.sessions.map(\.sessionId))
        let a = archived.filter { live.contains($0.key) }, m = markedIdle.filter { live.contains($0.key) }
        if a != archived || m != markedIdle { archived = a; markedIdle = m; save() }
    }

    private func save() {
        defaults.set(archived, forKey: "floatingArchived")
        defaults.set(markedIdle, forKey: "floatingMarkedIdle")
    }

    // MARK: Window

    private func makePanel() -> NSPanel {
        let panel = GlassPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: expandedHeight),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false          // menu-bar app: it's never the "active" app
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.minSize = Self.minSize

        // Frosted blur behind, rounded; SwiftUI draws on top of it.
        let glass = NSVisualEffectView()
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.cornerRadius = 16
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        let host = NSHostingView(rootView: FloatingPanelView(store: store, panel: self))
        host.frame = glass.bounds
        host.autoresizingMask = [.width, .height]
        glass.addSubview(host)
        panel.contentView = glass

        if !panel.setFrameUsingName("ClaudeTasksFloating"), let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.maxX - 320, y: screen.maxY - expandedHeight - 20))
        }
        panel.setFrameAutosaveName("ClaudeTasksFloating")
        return panel
    }
}

/// Borderless panels refuse key status by default; allowing it lets clicks land first time
/// and lets the scratch pad take typing (without bringing the app to the front).
private final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// MARK: - Views

/// How a session is drawn. `finished` is an idle session whose turn ended only a few minutes
/// ago: its result is probably worth a look, so it gets its own colour before fading to idle.
enum PanelLook: Hashable {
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
        case .idle: return Color.white.opacity(0.35)
        }
    }
}

struct FloatingPanelView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var panel: FloatingPanelController
    @AppStorage("floatingShowIdle") private var showIdle = false
    @State private var hoveringHeader = false
    /// Multi-select in the Idle section: ids picked for archiving.
    @State private var selecting = false
    @State private var selected: Set<String> = []
    /// Ticks so sessions move from "just finished" to idle without waiting for a store change.
    @State private var now = Date.now
    private let tick = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    private var shown: [Session] { store.sessions.filter { !panel.isArchived($0) } }
    private var waiting: [Session] { shown.filter { $0.state == .waiting } }
    private var busy: [Session] { shown.filter { $0.state == .busy } }
    private var finished: [Session] {
        shown.filter { PanelLook($0, now: now) == .finished && !panel.isMarkedIdle($0) }
    }
    private var idle: [Session] {
        shown.filter { $0.state == .idle && (PanelLook($0, now: now) == .idle || panel.isMarkedIdle($0)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !panel.isCollapsed {
                divider
                list.transition(.opacity)
                divider
                ScratchPad(isOpen: panel.isScratchOpen) { panel.toggleScratch() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Smoky tint over the blur, so it stays dark and legible over light windows too.
        .background(
            LinearGradient(colors: [Color(white: 0.10, opacity: 0.72), Color(white: 0.04, opacity: 0.82)],
                           startPoint: .top, endPoint: .bottom)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .onReceive(tick) { now = $0 }
        .onReceive(store.$sessions) { _ in now = .now; panel.prune() }
        .contextMenu {
            Button(panel.isCollapsed ? "Expand" : "Collapse") { panel.toggleCollapsed() }
            Toggle("Show idle sessions", isOn: $showIdle)
            Button(panel.isScratchOpen ? "Hide scratch pad" : "Show scratch pad") { panel.toggleScratch() }
            if panel.archivedCount > 0 {
                Button("Unarchive \(panel.archivedCount) hidden") { panel.unarchiveAll() }
            }
            Divider()
            Button("Unpin from desktop") { panel.hide() }
        }
    }

    private var divider: some View { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            StatusGlyph(look: overallLook)
            VStack(alignment: .leading, spacing: 1) {
                Text("Claude").font(.system(size: 13, weight: .semibold))
                Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if hoveringHeader {
                HStack(spacing: 2) {
                    IconButton(symbol: panel.isCollapsed ? "chevron.down" : "chevron.up",
                               help: panel.isCollapsed ? "Expand" : "Collapse") { panel.toggleCollapsed() }
                    IconButton(symbol: "xmark", help: "Unpin (bring it back from the menu bar)") { panel.hide() }
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 4) {
                    CountPill(n: waiting.count, color: PanelLook.waiting.tint)
                    CountPill(n: busy.count, color: PanelLook.busy.tint)
                    CountPill(n: finished.count, color: PanelLook.finished.tint)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: FloatingPanelController.headerHeight)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hoveringHeader = h } }
        .onTapGesture(count: 2) { panel.toggleCollapsed() }
    }

    private var overallLook: PanelLook {
        if !waiting.isEmpty { return .waiting }
        if !busy.isEmpty { return .busy }
        return finished.isEmpty ? .idle : .finished
    }

    private var summary: String {
        let w = waiting.count, b = busy.count, f = finished.count
        if w == 0 && b == 0 && f == 0 { return shown.isEmpty ? "No sessions" : "All quiet" }
        var parts: [String] = []
        if w > 0 { parts.append("\(w) need\(w == 1 ? "s" : "") you") }
        if b > 0 { parts.append("\(b) working") }
        if f > 0 { parts.append("\(f) just finished") }
        return parts.joined(separator: " · ")
    }

    // MARK: List

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if shown.isEmpty {
                    Text("Nothing running")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 24)
                }
                if !waiting.isEmpty { sectionLabel("Needs you") }
                ForEach(waiting) { row($0, .waiting) }
                if !busy.isEmpty { sectionLabel("Working") }
                ForEach(busy) { row($0, .busy) }
                if !finished.isEmpty { sectionLabel("Just finished") }
                ForEach(finished) { row($0, .finished) }
                if !idle.isEmpty { idleSection }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.never)
        .frame(maxHeight: .infinity)
    }

    // MARK: Idle section (folding, archive all, multi-select)

    @ViewBuilder
    private var idleSection: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showIdle.toggle() }
            } label: {
                HStack(spacing: 4) {
                    sectionText("Idle · \(idle.count)")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showIdle ? 90 : 0))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if selecting {
                let all = selected.count == idle.count
                TextButton(all ? "None" : "All") {
                    selected = all ? [] : Set(idle.map(\.id))
                }
                TextButton("Cancel") { endSelecting() }
            } else {
                Menu {
                    Button("Select…") {
                        withAnimation(.easeInOut(duration: 0.2)) { showIdle = true; selecting = true }
                    }
                    Button("Archive all \(idle.count) idle") {
                        withAnimation(.easeInOut(duration: 0.2)) { panel.archive(idle) }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 18, height: 14)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .foregroundStyle(.tertiary)
                .help("Archive idle sessions")
            }
        }
        .padding(.top, 10).padding(.bottom, 2).padding(.leading, 8).padding(.trailing, 6)

        if showIdle {
            if selecting {
                ForEach(idle) { s in
                    SelectableRow(session: s, isSelected: selected.contains(s.id)) {
                        if selected.contains(s.id) { selected.remove(s.id) } else { selected.insert(s.id) }
                    }
                }
                Button {
                    let picked = idle.filter { selected.contains($0.id) }
                    withAnimation(.easeInOut(duration: 0.2)) { panel.archive(picked) }
                    endSelecting()
                } label: {
                    Label(selected.isEmpty ? "Select sessions to archive" : "Archive \(selected.count)",
                          systemImage: "archivebox")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(PanelLook.finished.tint.opacity(selected.isEmpty ? 0.08 : 0.25))
                        )
                        .foregroundStyle(selected.isEmpty ? Color.secondary : PanelLook.finished.tint)
                }
                .buttonStyle(.plain)
                .disabled(selected.isEmpty)
                .padding(.horizontal, 4).padding(.top, 6)
            } else {
                ForEach(idle) { row($0, .idle) }
            }
        }
    }

    private func endSelecting() {
        withAnimation(.easeInOut(duration: 0.2)) { selecting = false; selected = [] }
    }

    /// The id includes the section, so a session moving between sections gets a fresh row.
    private func row(_ s: Session, _ look: PanelLook) -> some View {
        PanelRow(session: s, look: look,
                 archive: { withAnimation(.easeInOut(duration: 0.2)) { panel.archive(s) } },
                 markIdle: { withAnimation(.easeInOut(duration: 0.2)) { panel.markIdle(s) } })
            .id("\(look)-\(s.id)")
    }

    private func sectionLabel(_ title: String) -> some View {
        sectionText(title).padding(.top, 10).padding(.bottom, 2).padding(.horizontal, 8)
    }

    private func sectionText(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(.tertiary)
    }
}

/// Free-form notes at the bottom of the panel, saved as you type.
private struct ScratchPad: View {
    let isOpen: Bool
    let toggle: () -> Void
    @AppStorage("floatingScratchText") private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil").font(.system(size: 10, weight: .semibold))
                    Text("SCRATCH PAD").font(.system(size: 9.5, weight: .semibold)).tracking(0.8)
                    if !isOpen && !text.isEmpty {
                        Text(firstLine).font(.system(size: 10.5)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Always in the layout; only its height animates, in step with the window.
            editor
                .frame(height: isOpen ? FloatingPanelController.scratchHeight : 0, alignment: .top)
                .opacity(isOpen ? 1 : 0)
                .clipped()
                .allowsHitTesting(isOpen)
        }
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("Jot something down…")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .focused($focused)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)                  // breathing room inside the box
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(focused ? 0.07 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(focused ? 0.14 : 0.06), lineWidth: 1)
        )
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .frame(height: FloatingPanelController.scratchHeight)
    }

    private var firstLine: String {
        text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
    }
}

/// Small text-only action, for the Idle header while selecting.
private struct TextButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(PanelLook.finished.tint)
    }
}

/// An idle row in select mode: clicking toggles its checkmark instead of opening the chat.
private struct SelectableRow: View {
    let session: Session
    let isSelected: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? PanelLook.finished.tint : Color.secondary)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text(session.folder).font(.system(size: 10.5)).foregroundStyle(.tertiary).lineLimit(1)
                }
                Spacer(minLength: 6)
            }
            .padding(.vertical, 6).padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(isSelected ? 0.07 : (hovering ? 0.05 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Small coloured count, hidden when zero.
private struct CountPill: View {
    let n: Int
    let color: Color
    var body: some View {
        if n > 0 {
            Text("\(n)")
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(color)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(color.opacity(0.18)))
        }
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(.white.opacity(hovering ? 0.15 : 0.06)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// The header's icon: glows orange when something needs you, breathes green while working,
/// blue when the latest work just finished.
private struct StatusGlyph: View {
    let look: PanelLook
    @State private var breathe = false
    var body: some View {
        ZStack {
            Circle().fill(look.tint.opacity(0.18))
            Image(systemName: look == .finished ? "checkmark" : "sparkle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(look.tint)
                .scaleEffect(look == .busy && breathe ? 1.15 : 1)
                .rotationEffect(.degrees(look == .busy && breathe ? 20 : 0))
        }
        .frame(width: 30, height: 30)
        .shadow(color: look == .idle ? .clear : look.tint.opacity(0.6), radius: 8)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breathe = true }
        }
    }
}

/// Dot that pulses outward while a session is working.
private struct StatusDot: View {
    let look: PanelLook
    @State private var pulse = false
    var body: some View {
        ZStack {
            if look == .busy {
                Circle().stroke(look.tint, lineWidth: 1.5)
                    .scaleEffect(pulse ? 2.2 : 1)
                    .opacity(pulse ? 0 : 0.8)
            }
            Circle().fill(look.tint)
                .shadow(color: look == .waiting || look == .finished ? look.tint : .clear, radius: 4)
        }
        .frame(width: 7, height: 7)
        .frame(width: 16, height: 16)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

private struct PanelRow: View {
    let session: Session
    let look: PanelLook
    let archive: () -> Void
    let markIdle: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button { openSession(session) } label: {
                HStack(spacing: 8) {
                    StatusDot(look: look).id(look)   // restart the pulse on change
                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(look == .idle ? .secondary : .primary)
                            .lineLimit(1)
                        Text(session.entrypoint == "cli" ? "\(session.folder) · terminal" : session.folder)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if let since = session.statusSince {
                        TimelineView(.periodic(from: .now, by: 15)) { ctx in
                            Text(Self.short(since, now: ctx.date))
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(look == .idle ? .secondary : look.tint)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(session.cwd)

            Menu {
                Button("Open in Claude") { openSession(session) }
                Button("Mark as idle", action: markIdle)
                    .disabled(look != .finished)
                Button("Archive from panel", action: archive)
                Divider()
                SessionActions(session: session)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.secondary)
            .opacity(hovering ? 1 : 0)
            .help("More")
        }
        .padding(.vertical, 6)
        .padding(.leading, 6)
        .padding(.trailing, 2)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.white.opacity(hovering ? 0.08 : 0))
        )
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .contextMenu {
            Button("Mark as idle", action: markIdle).disabled(look != .finished)
            Button("Archive from panel", action: archive)
            Divider()
            SessionActions(session: session)
        }
    }

    /// "now", "4m", "2h", "3d".
    static func short(_ date: Date, now: Date) -> String {
        let s = max(0, now.timeIntervalSince(date))
        switch s {
        case ..<60: return "now"
        case ..<3600: return "\(Int(s / 60))m"
        case ..<86400: return "\(Int(s / 3600))h"
        default: return "\(Int(s / 86400))d"
        }
    }
}
