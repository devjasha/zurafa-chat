#if os(macOS)
import AppKit
import SwiftUI

/// A chat's turns in an AppKit table. SwiftUI's LazyVStack lays out and measures every turn again whenever
/// a chat is shown (each tab switch); here each turn's height is measured once per width and kept with its
/// feed, so showing a chat lays out only the rows on screen. Rows are still SwiftUI (`TurnView`).
public struct ChatList: NSViewRepresentable {
    public init(turns: [TurnView], earlier: (() -> Void)?, feed: ChatFeed, open: @escaping (String) -> Void, pinned: Binding<Bool>,
                scrolled: Binding<Bool> = .constant(false)) {
        (self.turns, self.earlier, self.feed, self.open, _pinned, _scrolled) = (turns, earlier, feed, open, pinned, scrolled)
    }

    let turns: [TurnView]
    /// Shows older turns; nil when all are shown.
    let earlier: (() -> Void)?
    let feed: ChatFeed
    /// Opens a file the agent changed.
    let open: (String) -> Void
    /// Whether new rows scroll the chat: true until the reader scrolls up, again once they are back at the bottom.
    @Binding var pinned: Bool
    /// Whether the chat has scrolled off its top, so a bar above it can draw its bottom line.
    @Binding var scrolled: Bool

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        let table = NSTableView()
        table.addTableColumn(NSTableColumn(identifier: Coordinator.column))
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = NSSize(width: 0, height: 20)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = c
        table.delegate = c
        let scroll = ChatScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 16, left: 0, bottom: 16, right: 0)
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.liveScroll), name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.liveScroll), name: NSScrollView.didEndLiveScrollNotification, object: scroll)
        // Any window's: the chat's window is known only once it is shown.
        NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.occlusion(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        c.table = table
        c.scroll = scroll
        return scroll
    }

    public func updateNSView(_ scroll: NSScrollView, context: Context) {
        let env = context.environment
        context.coordinator.rowEnvironment = (env.chatFollowing, env.chatReply)
        context.coordinator.update(self, scheme: env.colorScheme)
    }

    @MainActor public final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static let column = NSUserInterfaceItemIdentifier("turn")
        weak var table: NSTableView?
        weak var scroll: ChatScrollView?
        private var list: ChatList?
        private var scheme: ColorScheme = .dark
        /// What rows get from the chat, which their own hosting views can't inherit.
        var rowEnvironment: (following: ChatFollowing?, reply: ((ChatItem) -> Void)?) = (nil, nil)
        private var rows: [Row] = []
        private var width: CGFloat = 0
        private var lastOffset: CGFloat = 0
        private var shownOnce = false
        /// Between a live scroll's start and end: a trackpad, or the scroller dragged.
        private var liveScrolling = false
        /// One off-screen host measures rows that are not on screen.
        private lazy var sizer = NSHostingController(rootView: AnyView(EmptyView()))

        enum Row: Equatable {
            case earlier
            case turn(TurnView)
            var id: String { if case .turn(let t) = self { t.turn.id } else { "earlier" } }
        }

        func update(_ list: ChatList, scheme: ColorScheme) {
            self.list = list
            self.scheme = scheme
            guard let table else { return }
            let next = (list.earlier == nil ? [] : [Row.earlier]) + list.turns.map(Row.turn)
            let old = rows
            rows = next
            let oldIDs = old.map(\.id), newIDs = next.map(\.id)
            let changed = IndexSet(zip(old, next).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset))
            if oldIDs == newIDs {
                guard !changed.isEmpty else { return }
                table.reloadData(forRowIndexes: changed, columnIndexes: [0])
                table.noteHeightOfRows(withIndexesChanged: changed)
                // The live turn grew a line: glide up to it rather than snap.
                follow(animated: Self.motion)
            } else if !old.isEmpty, newIDs.starts(with: oldIDs) {
                let added = IndexSet(old.count..<next.count)
                let motion = Self.motion
                table.insertRows(at: added, withAnimation: motion ? .effectFade : [])
                if !changed.isEmpty {
                    table.reloadData(forRowIndexes: changed, columnIndexes: [0])
                    table.noteHeightOfRows(withIndexesChanged: changed)
                }
                follow(animated: motion)
            } else {
                // A new chat, or older turns added above: keep the reader's distance from the bottom.
                let fromBottom = scroll.map { table.frame.height - $0.contentView.bounds.maxY } ?? 0
                table.reloadData()
                if shownOnce, !list.pinned, let scroll {
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: max(table.frame.height - fromBottom - scroll.contentView.bounds.height, -16)))
                } else {
                    follow(animated: false)
                    // Once more after this pass: a chat being built has no size yet, so the first follow fell short.
                    DispatchQueue.main.async { [weak self] in self?.follow(animated: false) }
                }
                shownOnce = true
            }
        }

        /// A window hidden, minimized or covered (the app hidden too) stops following: a running reveal shows whole at once.
        /// Shown again, a chat at its bottom follows again.
        @objc func occlusion(_ note: Notification) {
            guard let window = scroll?.window, note.object as? NSWindow === window, let following = rowEnvironment.following else { return }
            if !window.occlusionState.contains(.visible) { following.on = false } else if list?.pinned == true { following.on = true }
        }

        private static var motion: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

        /// Scrolls to the newest row while pinned. An animated follow retargets one already gliding, so a burst of lines reads as one motion.
        private func follow(animated: Bool) {
            guard list?.pinned == true, let table, let scroll else { return }
            table.layoutSubtreeIfNeeded()
            let y = max(table.frame.height - scroll.contentView.bounds.height + scroll.contentInsets.bottom, -scroll.contentInsets.top)
            guard abs(scroll.contentView.bounds.origin.y - y) > 0.5 else { return }
            // A glide only where it is seen: AppKit leaves a hidden clip view's animated bounds where they were.
            if animated, scroll.window?.occlusionState.contains(.visible) == true {
                NSAnimationContext.runAnimationGroup { ctx in
                    // As the answer growing out of the typing bubble, so its bottom stays put.
                    ctx.duration = ChatMotion.morph
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                    scroll.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: y))
                }
            } else {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            }
            scroll.reflectScrolledClipView(scroll.contentView)
        }

        /// Shows the answer a reply quotes (found by its first line); the chat stops following the bottom.
        func jump(to snippet: String) {
            guard let table, let list, let index = rows.firstIndex(where: {
                if case .turn(let t) = $0, let a = t.turn.answer { ReplyQuote.snippet(a.text) == snippet } else { false }
            }) else { return }
            list.pinned = false
            table.scrollRowToVisible(index)
        }

        @objc func liveScroll(_ note: Notification) { liveScrolling = note.name == NSScrollView.willStartLiveScrollNotification }

        /// Unpins when the reader scrolls up, pins again near the bottom. Rows growing under a still offset change neither,
        /// nor does the chat moving by itself (a layout pass, a glide cut short, the work folding): only the reader unpins it.
        @objc func scrolled() {
            guard let table, let scroll, let list else { return }
            let clip = scroll.contentView.bounds
            if abs(clip.width - width) > 0.5, clip.width > 0 {
                width = clip.width
                table.noteHeightOfRows(withIndexesChanged: IndexSet(rows.indices))
                // Rewrapped rows changed the chat's height under it.
                if list.pinned { follow(animated: false) }
            }
            let gap = table.frame.height + scroll.contentInsets.bottom - clip.maxY
            // A discrete mouse wheel posts no live scroll, so a wheel event in the last moment counts too.
            let reader = liveScrolling || scroll.wheeled.map { Date().timeIntervalSince($0) < 0.3 } == true
            let pin: Bool? = gap < 40 ? true : reader && clip.origin.y < lastOffset - 0.5 ? false : nil
            lastOffset = clip.origin.y
            if let pin, pin != list.pinned { DispatchQueue.main.async { list.pinned = pin } }
            let off = clip.origin.y > 0.5 - scroll.contentInsets.top
            if off != list.scrolled { DispatchQueue.main.async { list.scrolled = off } }
        }

        // MARK: Rows

        public func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        private func content(_ row: Row) -> AnyView {
            let view: AnyView = switch row {
            case .earlier: AnyView(Button("Show earlier messages") { [weak self] in self?.list?.earlier?() }.buttonStyle(.link)
                .frame(maxWidth: .infinity))
            case .turn(let t): AnyView(t.equatable())
            }
            guard let open = list?.open else { return view }
            return AnyView(view
                .padding(.horizontal, 16).frame(maxWidth: ChatView.logWidth).frame(maxWidth: .infinity)
                .environment(\.openChatFile, open).environment(\.colorScheme, scheme)
                .environment(\.chatFollowing, rowEnvironment.following).environment(\.chatReply, rowEnvironment.reply)
                .environment(\.chatJump) { [weak self] in self?.jump(to: $0) })
        }

        public func tableView(_ tableView: NSTableView, heightOfRow index: Int) -> CGFloat {
            let row = rows[index], w = tableView.bounds.width
            guard w > 0, let feed = list?.feed else { return 20 }
            // A new table lays out at a passing width before its real one; keeping every width means neither is measured twice.
            let key = Int(w.rounded())
            if let known = feed.heights[row.id], known.row == row, let h = known.at[key] { return h }
            sizer.rootView = AnyView(content(row).fixedSize(horizontal: false, vertical: true))
            let h = max(1, sizer.sizeThatFits(in: CGSize(width: w, height: .greatestFiniteMagnitude)).height.rounded(.up))
            var at = feed.heights[row.id].flatMap { $0.row == row ? $0.at : nil } ?? [:]
            at[key] = h
            feed.heights[row.id] = (row, at)
            return h
        }

        public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
            let cell = tableView.makeView(withIdentifier: Self.column, owner: nil) as? Cell ?? Cell()
            cell.identifier = Self.column
            let row = rows[index], id = row.id
            // The row reports its own height: a fold opened in place, or text wrapping differently than measured.
            // While pinned it hangs from its bottom, as the chat does: a turn whose work folds keeps its answer in place
            // until the row follows.
            cell.host.rootView = AnyView(content(row).id(id).fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] h in self?.reported(id, h.rounded(.up)) }
                .frame(maxHeight: .infinity, alignment: list?.pinned == true ? .bottom : .top))
            return cell
        }

        public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

        private func reported(_ id: String, _ h: CGFloat) {
            guard let table, h > 0, let feed = list?.feed, let index = rows.firstIndex(where: { $0.id == id }) else { return }
            // Not measured at this width yet: noted all the same, so the row still follows.
            var known = feed.heights[id].flatMap { $0.row == rows[index] ? $0 : nil } ?? (row: rows[index], at: [:])
            let key = Int(table.bounds.width.rounded())
            if let old = known.at[key], abs(old - h) <= 0.5 { return }
            known.at[key] = h
            feed.heights[id] = known
            DispatchQueue.main.async { [weak self] in
                guard index < table.numberOfRows else { return }
                NSAnimationContext.runAnimationGroup { $0.duration = 0; table.noteHeightOfRows(withIndexesChanged: [index]) }
                self?.follow(animated: Self.motion)
            }
        }
    }

    /// Notes when the mouse wheel last turned.
    final class ChatScrollView: NSScrollView {
        var wheeled: Date?
        override class var isCompatibleWithResponsiveScrolling: Bool { true }
        override func scrollWheel(with event: NSEvent) {
            wheeled = Date()
            super.scrollWheel(with: event)
        }
    }

    /// A row: a SwiftUI host that takes its natural height and is never clipped by a row measured short.
    final class Cell: NSTableCellView {
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        override init(frame: NSRect) {
            super.init(frame: frame)
            host.sizingOptions = []
            host.translatesAutoresizingMaskIntoConstraints = true
            host.frame = bounds
            addSubview(host)
        }
        convenience init() { self.init(frame: .zero) }
        // Autoresizing applies size changes as deltas; once a row's height changed mid-animation the host drifted
        // from its cell for good (content centered and spilling over its neighbours), so the host is always set to the cell.
        override func resizeSubviews(withOldSize oldSize: NSSize) { host.frame = bounds }
        override func layout() {
            super.layout()
            if host.frame != bounds { host.frame = bounds }
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    }
}
#endif
