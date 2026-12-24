import Combine
import SwiftUI

// The answer as a thread (layout B3, animation A1), the same on the Mac and the iPhone: a line in the agent's color runs
// from the turn's fold line down the answer and ends in a dot at the action bar. A new answer is laid out once and
// uncovered from the top, block by block; the line and dot follow the uncovered edge.

/// What the agent spent on a turn, from zurafa-orch's `tokens` lines: the whole turn so far.
public struct TurnTokens: Equatable {
    public var output: Int
    public var input: Int?
    public var cache: Int?
    public var model: String?

    public init(output: Int, input: Int? = nil, cache: Int? = nil, model: String? = nil) {
        (self.output, self.input, self.cache, self.model) = (output, input, cache, model)
    }

    /// "86 tokens", "1.4k tokens".
    public var label: String { output == 1 ? "1 token" : "\(Self.short(output)) tokens" }

    /// The tooltip: what it wrote, read and cached, and the model and how long the turn took, each when known.
    public func detail(took: String? = nil) -> String {
        var lines = ["Output \(Self.grouped(output))"]
        let read = [input.map { "Input \(Self.short($0, decimalUnder: 100_000))" }, cache.map { "Cache \(Self.short($0, decimalUnder: 100_000))" }].compactMap { $0 }
        if !read.isEmpty { lines.append(read.joined(separator: " · ")) }
        let run = [model.map { "Model \($0)" }, took].compactMap { $0 }
        if !run.isEmpty { lines.append(run.joined(separator: " · ")) }
        return lines.joined(separator: "\n")
    }

    /// 86, 1.4k (one decimal under 10k, or `decimalUnder`), 12k, 1.2M.
    public static func short(_ n: Int, decimalUnder: Int = 10_000) -> String {
        func one(_ x: Double, _ unit: String) -> String {
            let s = String(format: "%.1f", (x * 10).rounded(.down) / 10)
            return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s) + unit
        }
        if n < 1000 { return "\(n)" }
        if n < decimalUnder { return one(Double(n) / 1000, "k") }
        if n < 1_000_000 { return "\(n / 1000)k" }
        return one(Double(n) / 1_000_000, "M")
    }

    static func grouped(_ n: Int) -> String {
        var s = String(n), out = ""
        while s.count > 3 { out = "," + s.suffix(3) + out; s.removeLast(3) }
        return s + out
    }
}

/// The user's reactions to answers: on this device only (nothing goes to the agent), kept across launches. One per answer.
@MainActor public final class ChatReactions: ObservableObject {
    public static let shared = ChatReactions()
    public static let key = "chatReactions"
    public static let kinds = ["👍", "❤️", "✓"]
    private let defaults: UserDefaults
    @Published public private(set) var all: [String: String]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        all = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    public subscript(id: String) -> String? { all[id] }

    /// Puts `kind` on the answer `id`, or takes it off when it is already there.
    public func toggle(_ kind: String, on id: String) {
        all[id] = all[id] == kind ? nil : kind
        defaults.set(all, forKey: Self.key)
    }
}

/// A reply to an answer: sent as a quote line ahead of the message, which the user's bubble shows as a quote.
public enum ReplyQuote {
    public static let limit = 120

    /// The answer's first line as plain text, at most `limit` characters.
    public static func snippet(_ text: String) -> String {
        let line = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty && !$0.hasPrefix("```") } ?? ""
        var plain = line.replacing(#/^(?:#+|>|[-*+]|\d+[.)])\s+/#, with: "")
        plain = plain.replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "\n", with: " ")
        return plain.count > limit ? plain.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : plain
    }

    /// "15:02": when the answer was written, as the quote names it.
    public static func time(_ date: Date?) -> String {
        guard let date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    /// The message with the quote ahead of it.
    public static func message(_ text: String, replyingTo answer: String, at: Date?) -> String {
        "> [Reply \(time(at))] \(snippet(answer))\n\n\(text)"
    }

    /// A message's quote and the rest of it, or nil for a message that quotes nothing.
    public static func parse(_ text: String) -> (time: String, snippet: String, rest: String)? {
        guard let m = text.prefixMatch(of: #/> \[Reply (\d{1,2}:\d{2})?\] ([^\n]*)(?:\n\n|\n|$)/#) else { return nil }
        return (String(m.1 ?? ""), String(m.2), String(text[m.range.upperBound...]))
    }
}

/// When each block of a new answer is uncovered: one line per 220 ms, at most 900 ms a block, 260 ms between blocks, all
/// times the speed (1.8, "slow"). A block with more than two waiting behind it takes at most 250 ms and no pause.
public enum RevealPlan {
    public static let speed = 1.8
    static let perLine = 0.22, cap = 0.9, pause = 0.26, queued = 0.25

    public struct Step: Equatable {
        public let start: Double
        public let duration: Double
        public var end: Double { start + duration }
    }

    /// The steps for blocks of `lines` lines each.
    public static func plan(lines: [Double], speed: Double = speed) -> [Step] {
        var out: [Step] = [], t = 0.0
        for (i, n) in lines.enumerated() {
            let crowded = lines.count - i - 1 > 2
            let natural = max(n, 1) * perLine
            let d = crowded ? min(natural * speed, queued) : min(natural, cap) * speed
            out.append(Step(start: t, duration: d))
            t += d + (crowded || i == lines.count - 1 ? 0 : pause * speed)
        }
        return out
    }

    /// How much of each block shows at `t` seconds, eased (0...1).
    public static func shown(at t: Double, _ steps: [Step]) -> [Double] {
        steps.map { s in
            let p = min(max((t - s.start) / max(s.duration, 0.001), 0), 1)
            return 1 - (1 - p) * (1 - p)
        }
    }

    /// Whether an answer that came in at `since` is still being uncovered: never for history, with Reduce Motion, or when
    /// the reader isn't following the chat (scrolled away, not on screen).
    public static func animates(since: Date?, still: Bool, following: Bool, total: Double, now: Date = Date()) -> Bool {
        guard let since, !still, following else { return false }
        return now.timeIntervalSince(since) < total
    }
}

/// Whether the reader follows the chat: at its bottom and on screen. An answer being uncovered shows at once when this goes off.
@MainActor public final class ChatFollowing: ObservableObject {
    @Published public var on = true
    public init() {}
}

/// When a new answer shows as the answer: when it came in, or later, when its turn stopped being live (`answered`), so
/// its first blocks aren't skipped while it waited as the turn's last step.
public func shownSince(_ arrived: Date?, _ answered: Date?) -> Date? {
    guard let arrived else { return nil }
    return max(arrived, answered ?? arrived)
}

extension EnvironmentValues {
    @Entry public var chatFollowing: ChatFollowing?
    /// Starts a reply to an answer: its quote goes into the composer.
    @Entry public var chatReply: ((ChatItem) -> Void)?
    /// Scrolls to the answer a quote names (by its snippet).
    @Entry public var chatJump: ((String) -> Void)?
}

/// The answers uncovered at once because the reader scrolled away mid-way: they stay whole when their rows are rebuilt.
@MainActor private var revealCut: Set<String> = []

let answerThreadSpace = "answerThread"

/// Each Markdown block of an answer reports where it lies, for `AnswerThread` to uncover it.
struct RevealFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) { value.merge(nextValue()) { $1 } }
    /// The same blocks, none moved or resized by a point or more.
    static func same(_ a: [Int: CGRect], _ b: [Int: CGRect]) -> Bool {
        a.count == b.count && a.allSatisfy { k, r in b[k].map { abs($0.minY - r.minY) < 1 && abs($0.height - r.height) < 1 } ?? false }
    }
}

extension View {
    /// Block `index` of an answer inside an `AnswerThread`; nil reports nothing.
    @ViewBuilder public func revealBlock(_ index: Int?) -> some View {
        if let index {
            background(GeometryReader { g in Color.clear.preference(key: RevealFrames.self, value: [index: g.frame(in: .named(answerThreadSpace))]) })
        } else {
            self
        }
    }
}

/// The dot that ends the line: breathing while the answer comes in, still once it is there, a hollow yellow ring while the
/// agent waits on the user. It settles with a little snap when an answer finishes coming in.
public struct ThreadDot: View {
    public enum State: Equatable { case streaming, done, waiting }
    public init(color: Color, state: State, settle: Int = 0, size: CGFloat = 8) { (self.color, self.state, self.settle, self.size) = (color, state, settle, size) }
    let color: Color
    let state: State
    let settle: Int
    var size: CGFloat = 8
    static let waitColor = Color(red: 0.878, green: 0.631, blue: 0)
    @Environment(\.accessibilityReduceMotion) private var still

    public var body: some View {
        let dot = Group {
            if state == .waiting { Circle().strokeBorder(Self.waitColor, lineWidth: 2) } else { Circle().fill(color) }
        }
        .frame(width: size, height: size)
        if still {
            dot
        } else if state == .streaming {
            dot.phaseAnimator([false, true]) { v, on in
                v.scaleEffect(on ? 0.8 : 1)
                    .background(Circle().fill(color.opacity(on ? 0.25 : 0)).frame(width: size + 8, height: size + 8))
            } animation: { _ in .easeInOut(duration: 0.7) }
        } else {
            dot.keyframeAnimator(initialValue: 1.0, trigger: settle) { v, s in v.scaleEffect(s) } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(1.7, duration: 0.01)
                    SpringKeyframe(1, duration: 0.45, spring: .init(duration: 0.45, bounce: 0.45))
                }
            }
        }
    }
}

/// Lays its content out whole once and takes `height` of it (all when nil), placed from the top.
struct RevealHeight: Layout {
    let height: CGFloat?
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: size.width, height: height.map { min($0, size.height) } ?? size.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

/// Where the answer will be while the agent works: a short line and the dot, breathing, or hollow and yellow while the
/// agent waits on the user.
public struct ThreadPending: View {
    public init(color: Color, waiting: Bool, lineX: CGFloat = 7, top: CGFloat = 4) { (self.color, self.waiting, self.lineX, self.top) = (color, waiting, lineX, top) }
    let color: Color
    let waiting: Bool
    var lineX: CGFloat = 7
    var top: CGFloat = 4

    public var body: some View {
        Color.clear.frame(height: 16)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    Capsule().fill(color.opacity(0.7)).frame(width: 2, height: 12 + top).offset(x: lineX - 1, y: -top)
                    ThreadDot(color: color, state: waiting ? .waiting : .streaming).offset(x: lineX - 4, y: 8)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(waiting ? "Waiting for you" : "Working")
    }
}

/// An answer with its line, dot and action bar. `answer` is its Markdown, whose blocks call `revealBlock(i)`; `bar` the
/// actions under it. `top` is how far the line reaches up past the answer, to the fold line.
public struct AnswerThread<Answer: View, Bar: View>: View {
    public init(id: String, since: Date?, color: Color, indent: CGFloat = 22, lineX: CGFloat = 7, lineHeight: CGFloat = 19, top: CGFloat = 4,
                @ViewBuilder answer: () -> Answer, @ViewBuilder bar: () -> Bar) {
        (self.id, self.since, self.color, self.indent, self.lineX, self.lineHeight, self.top) = (id, since, color, indent, lineX, lineHeight, top)
        (self.answer, self.bar) = (answer(), bar())
    }
    let id: String
    let since: Date?
    let color: Color
    let indent, lineX, lineHeight, top: CGFloat
    let answer: Answer
    let bar: Bar

    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.chatFollowing) private var following
    @State private var frames: [Int: CGRect] = [:]
    @State private var barMid: CGFloat = 0
    @State private var cut = false
    @State private var settle = 0
    @State private var finished = false

    private var steps: [RevealPlan.Step] {
        let blocks = frames.keys.sorted().map { frames[$0]! }
        return RevealPlan.plan(lines: blocks.map { Double(($0.height / lineHeight).rounded()) })
    }

    public var body: some View {
        let steps = steps, total = steps.last?.end ?? 0
        let fresh = !finished && !cut && !revealCut.contains(id)
        let animating = fresh && RevealPlan.animates(since: since, still: still, following: following?.on ?? true, total: frames.isEmpty ? 60 : total)
        Group {
            if animating, frames.isEmpty {
                // Laid out but not measured yet: hidden for the one pass until the blocks report where they lie.
                content(revealed: 0, done: false)
            } else if animating, let since {
                TimelineView(.animation) { ctx in
                    let t = ctx.date.timeIntervalSince(since)
                    content(revealed: revealed(RevealPlan.shown(at: t, steps)), done: false)
                }
                .task {
                    try? await Task.sleep(for: .seconds(max(0, total - Date().timeIntervalSince(since))))
                    guard !Task.isCancelled else { return }
                    finished = true
                    settle += 1
                }
            } else {
                content(revealed: nil, done: true)
            }
        }
        .onReceive(following?.$on.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { on in
            if !on, since != nil, !finished { cut = true; revealCut.insert(id) }
        }
    }

    /// How far down the answer shows, in the thread's space.
    private func revealed(_ shown: [Double]) -> CGFloat {
        let blocks = frames.keys.sorted().map { frames[$0]! }
        var y: CGFloat = 0
        for (b, p) in zip(blocks, shown) where p > 0 { y = b.minY + b.height * p }
        return y
    }

    private func content(revealed: CGFloat?, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Only the uncovered part takes room, so a chat kept at its bottom follows the text as it comes.
            RevealHeight(height: revealed) { answer.padding(.leading, indent) }
                .clipped()
            bar
                .padding(.leading, indent)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(answerThreadSpace)).midY } action: { barMid = $0 }
                .opacity(done ? 1 : 0)
                .animation(still ? nil : .easeOut(duration: 0.4), value: done)
        }
        .coordinateSpace(name: answerThreadSpace)
        // Pixel rounding moves every block by a fraction of a point as the uncovered height changes: taken as a change, that
        // would plan again, uncover again and move them again, a loop that lays the whole answer out many times a frame.
        .onPreferenceChange(RevealFrames.self) { new in if !RevealFrames.same(frames, new) { frames = new } }
        .overlay(alignment: .topLeading) {
            let y = done ? barMid : max(revealed ?? 0, 4)
            ZStack(alignment: .topLeading) {
                Capsule().fill(color.opacity(0.7)).frame(width: 2, height: max(0, y + top - 4)).offset(x: lineX - 1, y: -top)
                ThreadDot(color: color, state: done ? .done : .streaming, settle: settle).offset(x: lineX - 4, y: y - 4)
            }
            .allowsHitTesting(false)
            .animation(still || !done ? nil : .smooth(duration: 0.3), value: y)
        }
    }
}
