#if os(macOS)
import SwiftUI

/// Publishes a chat's lines as a reader prints them. A host whose lines come another way subclasses it and calls `publish`.
@MainActor open class ChatFeed: ObservableObject {
    @Published public var log = ChatLog() { didSet { cached = nil } }
    @Published public var problem: String?
    /// The chat redraws on every workspace change; rebuild its turns only when the log changes.
    private var cached: (live: Bool, turns: [ChatTurn])?

    public func turns(live: Bool) -> [ChatTurn] {
        if let cached, cached.live == live { return cached.turns }
        let turns = log.turns(live: live)
        cached = (live, turns)
        return turns
    }
    private var process: Process?
    /// `ChatList`'s measured row heights, kept with the feed so showing the chat again measures nothing.
    /// Per turn: the row as measured, and its height at each width it was shown at.
    var heights: [String: (row: ChatList.Coordinator.Row, at: [Int: CGFloat])] = [:]


    public init() {}

    /// Runs a reader that prints `follow` lines, e.g. `zurafa-orch follow --pane PANE`.
    public func start(_ executable: String, _ arguments: [String]) {
        guard process == nil else { return }
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = err
        // One update for all the chunks read while the main thread was busy, not one per chunk: a long
        // chat opens in one redraw instead of filling up and scrolling in steps.
        let lines = LineBuffer()
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            if chunk.isEmpty { h.readabilityHandler = nil; return }
            guard lines.take(chunk) else { return }
            Task { @MainActor in
                guard let self else { return }
                let batch = lines.drain()
                guard !batch.isEmpty else { return }
                var log = self.log
                log.add(batch)
                self.publish(log)
            }
        }
        p.terminationHandler = { [weak self] p in
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            guard p.terminationReason == .exit, p.terminationStatus != 0 else { return }
            Task { @MainActor in self?.problem = msg.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        do { try p.run(); process = p } catch { problem = "Cannot run \(p.executableURL!.lastPathComponent): \(error.localizedDescription)" }
    }

    /// Adds lines as they came.
    public func publish(_ lines: [String]) {
        var log = self.log
        log.add(lines.map { Data($0.utf8) })
        publish(log)
    }

    /// New lines rise into place once the chat has loaded; its history lands at once.
    private func publish(_ next: ChatLog) {
        if log.items.isEmpty || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            log = next
        } else {
            withAnimation(.snappy(duration: 0.3)) { log = next }
        }
    }

    /// Forgets the chat, to read another one.
    public func clear() {
        log = ChatLog()
        heights = [:]
    }

    /// Whether older lines are left to read than `log` holds. A subclass that pages calls `objectWillChange.send()` when it changes.
    open var hasEarlier: Bool { false }

    /// Reads older lines: a subclass that pages replaces `log` with them in front.
    open func earlier() async {}

    open func stop() {
        process?.terminate()
        process = nil
    }
}

/// Splits a byte stream into decoded lines on the pipe's reader queue and hands them to the main
/// thread in one batch, however many chunks came in meanwhile.
private final class LineBuffer: @unchecked Sendable {
    private var pending = Data()
    private let lock = NSLock()
    private var ready: [[String: JSONValue]] = []

    /// Decodes the whole lines in `chunk`; true when the main thread has to be woken for them.
    func take(_ chunk: Data) -> Bool {
        pending.append(chunk)
        guard let end = pending.lastIndex(of: UInt8(ascii: "\n")) else { return false }
        let decoded = pending[..<end].split(separator: UInt8(ascii: "\n")).compactMap { ChatLog.decode(Data($0)) }
        pending.removeSubrange(...end)
        guard !decoded.isEmpty else { return false }
        return lock.withLock {
            let wake = ready.isEmpty // a wakeup is already on its way otherwise
            ready += decoded
            return wake
        }
    }

    func drain() -> [[String: JSONValue]] {
        lock.withLock { defer { ready = [] }; return ready }
    }
}
#endif
