import Combine
import Foundation

// For macOS and iOS: what `zurafa-orch follow` says, as chat turns and agent settings.

/// One entry of an agent conversation, as `zurafa-orch follow` prints it; a tool call carries its result.
public struct ChatItem: Identifiable, Equatable {
    public enum Kind: String { case user, assistant, tool }
    public let id: String
    public let kind: Kind
    public var text = ""
    public var tool = ""
    public var input = ""
    /// What the agent says the call is for, shown instead of its command.
    public var title = ""
    public var result: String?
    public var ok = true
    /// When the agent wrote it, and when its result came back.
    public var at: Date?
    public var end: Date?
    /// When it came in while the chat was open; nil for history. The chat streams its text in from then.
    public var arrived: Date?
    /// The file changes of an edit tool, shown as diffs.
    public var edits: [FileEdit] = []
    /// What the agent asks the user (Claude's AskUserQuestion), for a chat to answer.
    public var questions: [AgentQuestion] = []
}

/// A question an agent puts to the user, with the options it offers.
public struct AgentQuestion: Equatable {
    public struct Option: Equatable {
        public let label: String
        public let detail: String
    }
    public let header: String
    public let question: String
    public let multiple: Bool
    public let options: [Option]

    public enum Answer: Equatable {
        /// The options picked, from 0: one for a single choice.
        case picks([Int])
        /// A typed answer instead of an option (single choice only).
        case other(String)
    }

    /// The keys Claude Code's question prompt takes for `answers`, one step each: an option's number
    /// picks it (and moves on, for a single choice) or ticks it; Tab leaves a multiple choice; the
    /// number after the options types an answer, ended by Return. Several questions, or a multiple
    /// choice, end on a review whose first entry submits.
    public static func keys(for questions: [AgentQuestion], answers: [Answer]) -> [String] {
        var keys: [String] = []
        for (q, answer) in zip(questions, answers) {
            switch answer {
            case .picks(let picks):
                keys += picks.map { "\($0 + 1)" }
                if q.multiple { keys.append("\t") }
            case .other(let text):
                keys += ["\(q.options.count + 1)", text.replacingOccurrences(of: "\n", with: " "), "\r"]
            }
        }
        if questions.count > 1 || questions.contains(where: \.multiple) { keys.append("1") }
        return keys
    }
}

/// One change a tool made to a file: the text it replaced and the text it wrote (empty for a new file).
public struct FileEdit: Equatable {
    public let path: String
    public let old: String
    public let new: String
    /// Worked out once: views read it several times per redraw.
    public let lines: [Line]

    public init(path: String = "", old: String = "", new: String = "") {
        (self.path, self.old, self.new) = (path, old, new)
        lines = Self.diff(old, new)
    }

    public enum Mark { case same, removed, added }
    public struct Line: Equatable {
        public let mark: Mark
        public let text: String
        /// Its line number from 0: in the old text for a removed line, in the new text otherwise.
        public let at: Int
    }

    /// The change line by line, in reading order: removed lines before the added ones that replace them.
    private static func diff(_ old: String, _ new: String) -> [Line] {
        let split = { (s: String) -> [String] in
            var l = s.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if l.last == "" { l.removeLast() }
            return l
        }
        let a = split(old), b = split(new)
        var removed = Set<Int>(), added = Set<Int>()
        for change in b.difference(from: a) {
            switch change {
            case .remove(let i, _, _): removed.insert(i)
            case .insert(let i, _, _): added.insert(i)
            }
        }
        var out: [Line] = [], i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, removed.contains(i) { out.append(Line(mark: .removed, text: a[i], at: i)); i += 1 }
            else if j < b.count, added.contains(j) { out.append(Line(mark: .added, text: b[j], at: j)); j += 1 }
            else if i < a.count, j < b.count { out.append(Line(mark: .same, text: b[j], at: j)); i += 1; j += 1 }
            else { break }
        }
        return out
    }
}

/// One exchange: what the user sent, the work the agent did for it, and the answer it ended on.
public struct ChatTurn: Identifiable, Equatable {
    public var id: String
    public var user: ChatItem?
    public var work: [ChatItem] = []
    public var answer: ChatItem?
    public var start: Date? { user?.at ?? work.first?.at }
    /// The user message as it reads, in order: notes from other agents, a compaction's summary, what the user typed.
    public var notes: [UserNote] { user.map { userNotes($0.text) } ?? [] }
    /// Turns joined to this one because their notes only repeated earlier ones (`ChatLog.turns`); their notes, work and
    /// answer are in `work`.
    public var joined = 0
    /// The notes that only repeat one from the same sender in the last 10 minutes, as "ITEM#INDEX" (the user item's id and
    /// the note's place in its `userNotes`): they show as a checkmark.
    public var repeats: Set<String> = []
    /// What the agent spent on the turn (zurafa-orch `tokens` lines); nil when the transcript doesn't say.
    public var tokens: TurnTokens?

    /// The notes from other agents that open the turn's fold as its first steps: all but blocked and error notes, which
    /// stay lines of their own (Review).
    public var reports: [UserNote] { notes.filter(\.inFold) }
    /// "+1 report": the joined turns, on the fold's line.
    public var joinedLabel: String? { joined == 0 ? nil : joined == 1 ? "+1 report" : "+\(joined) reports" }

    /// The fold's line, in three parts around the sender, whose face goes between: "giratina worked for 2s", or for a turn
    /// notes opened, "giratina · Report from" reshiram "· 2s" (with " +1" for more senders).
    /// How long the turn worked, "1m 40s"; nil when its times don't say.
    public var took: String? { start.flatMap { s in end.flatMap { e in e > s ? duration(e.timeIntervalSince(s)) : nil } } }

    public func foldTitle(_ name: String) -> (head: String, from: String?, tail: String) {
        var from: [String] = []
        for n in reports where !from.contains(noteSender(n.from).name) { from.append(noteSender(n.from).name) }
        guard let first = from.first else {
            return (took.map { "\(name) worked for \($0)" } ?? (work.isEmpty ? "\(name) worked" : "\(name) worked · \(work.count) steps"), nil, "")
        }
        return ("\(name) · \(from.count > 1 ? "Reports" : "Report") from", first, (from.count > 1 ? " +\(from.count - 1)" : "") + (took.map { " · \($0)" } ?? ""))
    }

    /// A file the turn's work changed, with the lines its edits added and removed in all.
    public struct FileChange: Equatable {
        public let path: String
        public var added = 0
        public var removed = 0
    }

    /// The files this turn changed, in the order it first touched them; edits that failed changed nothing.
    public var changedFiles: [FileChange] {
        var out: [FileChange] = []
        for item in work where item.ok {
            for edit in item.edits where !edit.path.isEmpty {
                let lines = edit.lines
                let i = out.firstIndex { $0.path == edit.path } ?? { out.append(FileChange(path: edit.path)); return out.count - 1 }()
                out[i].added += lines.filter { $0.mark == .added }.count
                out[i].removed += lines.filter { $0.mark == .removed }.count
            }
        }
        return out
    }
    /// The work as it reads: the notes that opened it (and those of joined turns, where they came), what the agent says,
    /// and the calls it makes in between as one group each.
    public var steps: [ChatStep] {
        var out = user.map(noteSteps) ?? []
        for item in work {
            if item.kind == .user { out += noteSteps(item) }
            else if item.kind == .tool, let last = out.last, last.items[0].kind == .tool { out[out.count - 1].items.append(item) }
            else { out.append(ChatStep(items: [item])) }
        }
        return out
    }
    public var end: Date? { (work + [answer].compactMap { $0 }).compactMap { $0.end ?? $0.at }.max() }

    private func noteSteps(_ item: ChatItem) -> [ChatStep] {
        userNotes(item.text).enumerated().compactMap { i, n in
            n.inFold ? ChatStep(items: [item], note: n, repeats: repeats.contains("\(item.id)#\(i)"), key: "\(item.id)#\(i)") : nil
        }
    }
}

extension UserNote {
    /// The note goes into the lead's work fold: a note from another agent, but not a blocked or error line.
    public var inFold: Bool { kind == .note && ![.blocked, .error].contains(noteStatus(text)?.kind) }
}

/// How long a note from the same sender counts as a repeat (display only: the agent got every note).
let repeatWindow: TimeInterval = 600
/// The longest lead answer (in characters) that still lets a round of repeats join the one before.
let shortAnswer = 200

/// Marks the notes that only repeat one from the same sender in the last 10 minutes: the same words again, or
/// "finished its turn" whose words are empty or begin the sender's report (zurafa-orch cuts them at 400, with …).
/// A turn whose user message is nothing but such repeats joins the one before it, as its `work`, so the chat
/// shows one round, not a second one about nothing new, but only when the agent's answer to it is short (an
/// acknowledgement): a longer answer is news of its own and keeps its row. Blocked and error notes are never repeats.
func joinRepeats(_ turns: [ChatTurn]) -> [ChatTurn] {
    let squeeze = { (s: String) in s.replacingOccurrences(of: "‹", with: "<").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    var out: [ChatTurn] = [], seen: [(from: String, text: String, words: Bool, at: Date)] = []
    for var turn in turns {
        guard let user = turn.user, let at = user.at else { out.append(turn); continue }
        let parts = userNotes(user.text)
        var all = !parts.isEmpty
        for (i, n) in parts.enumerated() {
            guard n.inFold else { all = false; continue }
            let status = noteStatus(n.text), text = squeeze(n.text)
            var detail = squeeze(status?.detail ?? "")
            if detail.hasSuffix("…") { detail.removeLast() }
            let repeats = seen.contains { s in
                s.from == n.from && at.timeIntervalSince(s.at) <= repeatWindow
                    && (s.text == text || status?.kind == .finished && s.words && s.text.hasPrefix(detail))
            }
            if repeats { turn.repeats.insert("\(user.id)#\(i)") } else { all = false }
            seen.append((n.from, text, status == nil, at))
        }
        let short = (turn.answer?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count <= shortAnswer
        if all, short, var before = out.popLast() {
            before.work += [user] + turn.work + [turn.answer].compactMap { $0 }
            before.repeats.formUnion(turn.repeats)
            before.joined += 1 + turn.joined
            out.append(before)
        } else {
            out.append(turn)
        }
    }
    return out
}

/// A part of a user message. Zurafa types notes from other Zurs and crew into an agent as user messages,
/// several at a time and between the user's own words, and Claude Code starts a compacted conversation
/// with a summary as one.
public struct UserNote: Equatable {
    public enum Kind: String { case note, summary, user }
    public var kind: Kind
    /// Who sent a note: a Zur's name or a crew pane's label. Empty for the other kinds.
    public var from = ""
    public var text: String
    /// The pasted screenshots of a user part (`@/…/zurafa-paste-*.png` lines), as paths.
    public var images: [String] = []
}

/// A note's sender as it reads: "giratina@studio" is the Zur giratina on the host studio.
public func noteSender(_ from: String) -> (name: String, host: String?) {
    guard let at = from.lastIndex(of: "@"), at != from.startIndex else { return (from, nil) }
    return (String(from[..<at]), String(from[from.index(after: at)...]))
}

/// A user message's parts in order, as the web's `ChatModel.userNotes`: each `<zurafa from="X">TEXT</zurafa>` is a
/// note, the text around them the user's (without `<pasted_content …>` wrappers and screenshot lines); a
/// compaction's summary is one part. An empty message has none.
public func userNotes(_ text: String) -> [UserNote] {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.hasPrefix("This session is being continued from a previous conversation") { return [UserNote(kind: .summary, text: t)] }
    let bare = t.replacing(#/<\/?pasted_content[^>]*>/#, with: "")
    var out: [UserNote] = [], at = bare.startIndex
    for m in bare.matches(of: #/<zurafa from="([^"]*)">([\s\S]*?)<\/zurafa>/#) {
        out += typed(bare[at..<m.range.lowerBound])
        // "captain NAME" is a Zur, "t30 zur: NAME" a Zur's pane, "t45 LABEL" a crew pane.
        let from = String(m.1).replacing(#/^captain /#, with: "").replacing(#/^t\d+ (?:zur: )?/#, with: "")
        out.append(UserNote(kind: .note, from: from, text: String(m.2).trimmingCharacters(in: .whitespacesAndNewlines)))
        at = m.range.upperBound
    }
    return out + typed(bare[at...])
}

/// A note about how another agent's turn went, which the chat shows as one line: zurafa-orch's own notes,
/// "finished its turn: WORDS", "is blocked (KIND)", "is waiting on a dialog on its device", "hit an error: WORDS",
/// "exited (exit N)", each maybe ending "; see zurafa read PANE".
public struct NoteStatus: Equatable {
    public enum Kind: String { case finished, blocked, error, exited }
    public var kind: Kind
    /// What happened, as the line says it: "finished its turn", "needs approval", "hit an error".
    public var verb: String
    /// What the agent last said, or the error; shown when the line opens. Empty for none.
    public var detail = ""
    /// The pane it is about, which Review opens.
    public var pane: String?
}

/// The status line a note's text is, or nil for a note with words of its own (a bubble).
public func noteStatus(_ text: String) -> NoteStatus? {
    var t = text.trimmingCharacters(in: .whitespacesAndNewlines), pane: String?
    if let m = t.firstMatch(of: #/;\s*see zurafa read (\S+)$/#) { pane = String(m.1); t = String(t[..<m.range.lowerBound]) }
    func after(_ prefix: String) -> String? {
        guard t.hasPrefix(prefix) else { return nil }
        let rest = t.dropFirst(prefix.count)
        return rest.isEmpty ? "" : rest.hasPrefix(": ") ? String(rest.dropFirst(2)) : nil
    }
    if let d = after("finished its turn") { return NoteStatus(kind: .finished, verb: "finished its turn", detail: d, pane: pane) }
    if let d = after("hit an error") { return NoteStatus(kind: .error, verb: "hit an error", detail: d, pane: pane) }
    if let m = t.wholeMatch(of: #/is blocked \(([^)]*)\)/#) {
        return NoteStatus(kind: .blocked, verb: m.1 == "permission" ? "needs approval" : "is waiting for you", pane: pane)
    }
    if t == "is waiting on a dialog on its device" { return NoteStatus(kind: .blocked, verb: "is waiting on a dialog", pane: pane) }
    if t.wholeMatch(of: #/exited(?: \(exit -?\d+\))?/#) != nil { return NoteStatus(kind: .exited, verb: t, pane: pane) }
    return nil
}

/// What the user typed, its screenshots taken out (whole lines, or tokens leading the first line); nothing when that
/// leaves nothing.
private func typed(_ s: Substring) -> [UserNote] {
    var images: [String] = []
    var s = s.drop { $0.isWhitespace }
    // "@/abs/path/zurafa-paste-….png" tokens: the iPhone put them ahead of the text on one line.
    while let m = s.prefixMatch(of: #/@((?:\/|[A-Za-z]:[\\\/])\S*[\\\/]zurafa-paste-[^\\\/\s]*\.(?:png|jpe?g))(?=\s|$)/#) {
        images.append(String(m.1))
        s = s[m.range.upperBound...].drop { $0 == " " || $0 == "\t" }
    }
    let text = s.split(separator: "\n", omittingEmptySubsequences: false).filter { line in
        guard let m = line.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/@(.+[\\\/]zurafa-paste-[^\\\/]*\.(?:png|jpe?g))/#) else { return true }
        images.append(String(m.1))
        return false
    }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty && images.isEmpty ? [] : [UserNote(kind: .user, text: text, images: images)]
}

/// A message the agent wrote while working, or the run of tool calls between two messages.
public struct ChatStep: Identifiable, Equatable {
    public var items: [ChatItem]
    /// A note from another agent (its user item is `items[0]`), drawn with the sender's face.
    public var note: UserNote?
    /// The note only repeats an earlier one: a checkmark, not its words.
    public var repeats = false
    var key: String?
    public var id: String { key ?? items[0].id }
    public var isTools: Bool { items[0].kind == .tool }
    /// Calls that haven't come back. An edit's or command's failure is one of `failed`.
    public var running: [ChatItem] { items.filter { $0.kind == .tool && $0.result == nil } }
    public var failed: Int { items.filter { !$0.ok }.count }

    /// "Ran 5 commands · edited 2 files".
    public var summary: String {
        var counts: [(String, Int)] = []
        func add(_ kind: String, _ n: Int = 1) {
            if let i = counts.firstIndex(where: { $0.0 == kind }) { counts[i].1 += n } else { counts.append((kind, n)) }
        }
        for item in items where item.edits.isEmpty {
            switch item.tool.lowercased() {
            case "bash", "shell", "exec", "exec_command", "local_shell", "terminal", "execute_code": add("command")
            case "read", "view", "notebookread", "read_file": add("read")
            case "grep", "glob", "search", "find", "ls", "search_files": add("search")
            case "webfetch", "websearch", "web_search", "fetch": add("web")
            default: add("other")
            }
        }
        let files = Set(items.flatMap(\.edits).map(\.path)).count
        if files > 0 { add("edit", files) }
        let text = counts.map { kind, n in
            let s = n == 1 ? "" : "s"
            return switch kind {
            case "command": "ran \(n) command\(s)"
            case "read": "read \(n) file\(s)"
            case "search": "searched \(n) time\(s)"
            case "web": "looked up \(n) page\(s)"
            case "edit": "edited \(n) file\(s)"
            default: "used \(n) other tool\(s)"
            }
        }.joined(separator: " · ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// Folds `follow` lines into chat items: results join the tool call they answer.
public struct ChatLog {
    public init() {}

    public private(set) var items: [ChatItem] = []
    private var index: [String: Int] = [:]
    /// The agent has no transcript zurafa-orch can read: only its answers come in, so the view
    /// keeps the messages it sends itself.
    public private(set) var statusOnly = false
    /// What such a chat says while it is empty.
    public static let statusOnlyNote = "Zurafa can't read this agent's conversation. Only answers it reports show here; the terminal has everything."
    /// The model, effort and permission mode the agent last showed running with.
    public private(set) var settings = AgentSettings()
    /// How full the context is and how much of the plan limit is spent, as the agent last reported.
    public private(set) var usage = AgentUsage()
    /// Each turn's tokens, by the turn's id (its user item's, or "start").
    public private(set) var tokens: [String: TurnTokens] = [:]
    /// The turn `tokens` lines are about: the one the last user item opened.
    private var turnID = "start"

    /// A message typed in the chat, for an agent whose transcript can't show it.
    public mutating func sent(_ text: String) {
        guard statusOnly else { return }
        items.append(ChatItem(id: "sent-\(items.count)", kind: .user, text: text, at: Date()))
    }

    public mutating func add(_ line: Data) {
        if let v = Self.decode(line) { add(v) }
    }

    /// Adds a batch of lines. What joins a log that already had items arrived live; a first batch is history.
    public mutating func add(_ lines: [[String: JSONValue]]) {
        let had = items.count
        lines.forEach { add($0) }
        guard had > 0 else { return }
        let now = Date()
        for i in items.indices where i >= had { items[i].arrived = now }
    }

    public mutating func add(_ lines: [Data]) { add(lines.compactMap(Self.decode)) }

    /// One `follow` line, decoded: done off the main thread, where a long chat's history costs the most.
    public static func decode(_ line: Data) -> [String: JSONValue]? {
        try? JSONDecoder().decode(JSONValue.self, from: line).object
    }

    public mutating func add(_ v: [String: JSONValue]) {
        guard let kind = v["kind"]?.string else { return }
        let s = { (k: String) in v[k]?.string ?? "" }
        let at = v["at"]?.string.flatMap { try? Self.iso.parse($0) }
        if kind == "mode" {
            statusOnly = s("mode") == "status"
            // The transcript that takes over shows the messages sent here itself.
            if !statusOnly { items.removeAll { $0.id.hasPrefix("sent-") }; index = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) }) }
            return
        }
        if kind == "settings" {
            settings.merge(AgentSettings(model: v["model"]?.string, effort: v["effort"]?.string, mode: v["mode"]?.string))
            return
        }
        if kind == "usage" {
            if let n = v["context"]?.number, let w = v["window"]?.number, w > 0 { usage.context = n / w }
            if let n = v["limit"]?.number { usage.limit = n / 100 }
            if let n = v["limitMinutes"]?.number { usage.limitHours = Int(n / 60) }
            return
        }
        if kind == "tokens" {
            guard let out = v["output"]?.number else { return }
            let int = { (k: String) in v[k]?.number.map { Int($0) } }
            tokens[turnID] = TurnTokens(output: Int(out), input: int("input"), cache: int("cache"), model: v["model"]?.string)
            return
        }
        if kind == "result" {
            guard let i = index[s("for")] else { return }
            items[i].result = s("text")
            items[i].end = at
            if case .bool(let ok) = v["ok"] { items[i].ok = ok }
            return
        }
        guard let k = ChatItem.Kind(rawValue: kind), !s("id").isEmpty, index[s("id")] == nil else { return }
        index[s("id")] = items.count
        if k == .user { turnID = s("id") }
        let edits = (v["edits"]?.array ?? []).compactMap(\.object).map {
            FileEdit(path: $0["path"]?.string ?? "", old: $0["old"]?.string ?? "", new: $0["new"]?.string ?? "")
        }
        let questions = (v["questions"]?.array ?? []).compactMap(\.object).map { q in
            AgentQuestion(header: q["header"]?.string ?? "", question: q["question"]?.string ?? "",
                          multiple: q["multiSelect"] == .bool(true),
                          options: (q["options"]?.array ?? []).compactMap(\.object).map {
                              AgentQuestion.Option(label: $0["label"]?.string ?? "", detail: $0["description"]?.string ?? "")
                          })
        }
        items.append(ChatItem(id: s("id"), kind: k, text: s("text"), tool: s("tool"), input: s("input"), title: s("title"), at: at, edits: edits, questions: questions))
    }
    private static let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// Each user message opens a turn; its last assistant text is the answer, everything before it the
    /// work. The turn the agent is still on has no answer yet: its latest text may be a step, not the end.
    public func turns(live: Bool) -> [ChatTurn] {
        var out: [ChatTurn] = []
        for item in items {
            if item.kind == .user { out.append(ChatTurn(id: item.id, user: item)); continue }
            if out.isEmpty { out.append(ChatTurn(id: "start")) }
            out[out.count - 1].work.append(item)
        }
        for i in out.indices where !(live && i == out.count - 1) {
            if out[i].work.last?.kind == .assistant { out[i].answer = out[i].work.removeLast() }
            out[i].tokens = tokens[out[i].id]
        }
        return joinRepeats(out)
    }

    /// Whether the chat shows the last turn as live: while the agent works or waits, and for up to `hold` seconds after it
    /// stopped (`endedAt`) until its answer is read, so the typing bubble stays until the answer takes its place.
    public func liveForChat(state live: Bool, endedAt: Date?, now: Date = Date()) -> Bool {
        live || (endedAt.map { now.timeIntervalSince($0) < Self.hold } ?? false) && items.last?.kind != .assistant
    }
    /// How long a turn that stopped without an answer (Esc, an error, a last tool call) stays live.
    public static let hold: TimeInterval = 2
}

/// Fractions from 0 to 1; nil when the agent doesn't say.
public struct AgentUsage: Equatable {
    public init(context: Double? = nil, limit: Double? = nil, limitHours: Int? = nil) { (self.context, self.limit, self.limitHours) = (context, limit, limitHours) }

    public var context: Double?
    public var limit: Double?
    public var limitHours: Int?
}

public func duration(_ seconds: TimeInterval) -> String {
    let s = max(1, Int(seconds.rounded()))
    if s < 60 { return "\(s)s" }
    return s % 60 == 0 ? "\(s / 60)m" : "\(s / 60)m \(s % 60)s"
}

/// What an agent runs with, as its transcript shows (`settings` lines from `zurafa-orch follow`);
/// nil is the agent's own default. Modes use Claude Code's names for every agent.
public struct AgentSettings: Equatable {
    public init(model: String? = nil, effort: String? = nil, mode: String? = nil) { (self.model, self.effort, self.mode) = (model, effort, mode) }

    public var model: String?
    public var effort: String?
    public var mode: String?
    /// The command-line flags that start `agent` with what was picked; unpicked keeps its default.
    public func startFlags(_ agent: String) -> [String] {
        let s = self
        switch agent {
        case "claude":
            return (s.model.map { ["--model", $0] } ?? []) + (s.effort.map { ["--effort", $0] } ?? [])
                + (s.mode.map { ["--permission-mode", $0] } ?? [])
        case "codex":
            let access: [String: [String]] = ["manual": ["-a", "untrusted"], "acceptEdits": ["-a", "on-request", "-s", "workspace-write"],
                                              "auto": ["-a", "never", "-s", "workspace-write"], "bypassPermissions": ["--dangerously-bypass-approvals-and-sandbox"]]
            return (s.model.map { ["-m", $0] } ?? []) + (s.effort.map { ["-c", "model_reasoning_effort=\($0)"] } ?? [])
                + (s.mode.flatMap { access[$0] } ?? [])
        case "pi":
            return (s.model.map { ["--model", $0] } ?? []) + (s.effort.map { ["--thinking", $0] } ?? [])
        default:
            return []
        }
    }

    public mutating func merge(_ other: AgentSettings) {
        model = other.model ?? model
        effort = other.effort ?? effort
        mode = other.mode ?? mode
    }
}

public struct AgentModel: Identifiable, Hashable, Decodable {
    public init(id: String, name: String, efforts: [String] = []) { (self.id, self.name, self.efforts) = (id, name, efforts) }

    public let id: String
    public let name: String
    public var efforts: [String] = []
}

/// Permission modes, by Claude Code's name, as the access menu shows them.
public struct AccessMode {
    public let id: String, title: String, icon: String, detail: String
    public static let all = [
        AccessMode(id: "manual", title: "Supervised", icon: "lock", detail: "Ask before commands and file changes."),
        AccessMode(id: "acceptEdits", title: "Auto-accept edits", icon: "square.and.pencil", detail: "Auto-approve edits, ask before other actions."),
        AccessMode(id: "auto", title: "Auto", icon: "sparkles", detail: "The agent decides what needs your approval."),
        AccessMode(id: "bypassPermissions", title: "Full access", icon: "exclamationmark.shield", detail: "Allow commands and edits without asking."),
    ]
    public static let plan = AccessMode(id: "plan", title: "Plan mode", icon: "lightbulb", detail: "Review a plan before building.")
    public static func of(_ id: String?) -> AccessMode? { (all + [plan]).first { $0.id == id } }
}


/// A slash command or skill an agent offers, as `zurafa-orch commands` lists it.
public struct AgentCommand: Decodable, Hashable {
    public let name: String
    public let description: String
    /// builtin, command or skill.
    public let kind: String
}

/// One suggestion under the composer: what it inserts, and how the list shows it.
public struct Suggestion: Hashable, Identifiable {
    public let insert: String
    public let title: String
    public let detail: String
    public let icon: String
    public var id: String { insert }
}

/// Completes the word typed at the end of a draft: a slash command at its start ("/"), a Codex
/// skill anywhere ("$"), or a Zur, file or folder of the project ("@").
// shortcut: completes the draft's last word, not the word at the cursor; track the selection if people edit mid-text.
public enum Completion {
    public static let limit = 40

    /// The word being completed, with its trigger character; nil when nothing asks for suggestions.
    public static func token(_ draft: String) -> Substring? {
        let start = draft.lastIndex(where: \.isWhitespace).map { draft.index(after: $0) } ?? draft.startIndex
        let word = draft[start...]
        switch word.first {
        case "/": return draft[..<start].allSatisfy(\.isWhitespace) ? word : nil
        case "@", "$": return word
        default: return nil
        }
    }

    public static func suggestions(_ draft: String, commands: [AgentCommand], files: [String], zurs: [String] = []) -> [Suggestion] {
        guard let word = token(draft), let trigger = word.first else { return [] }
        let query = word.dropFirst().lowercased()
        if trigger == "@" {
            // Zurs first: tagging one puts the chat in its crew.
            let tags = zurs.filter { $0.hasPrefix(query) }.sorted().map {
                Suggestion(insert: "@" + $0, title: $0, detail: "Zur · the chat joins its crew", icon: "person.crop.circle")
            }
            let ranked = files.lazy.compactMap { path -> (Int, String)? in
                let lower = path.lowercased()
                let name = (lower.hasSuffix("/") ? String(lower.dropLast()) : lower).split(separator: "/").last.map(String.init) ?? lower
                if query.isEmpty { return path.dropLast().contains("/") ? nil : (0, path) }
                if name.hasPrefix(query) { return (0, path) }
                if lower.hasPrefix(query) { return (1, path) }
                return lower.contains(query) ? (2, path) : nil
            }
            return tags + ranked.sorted { ($0.0, $0.1.count, $0.1) < ($1.0, $1.1.count, $1.1) }.prefix(limit).map {
                let dir = $0.1.hasSuffix("/")
                return Suggestion(insert: "@" + $0.1, title: $0.1, detail: "", icon: dir ? "folder" : "doc")
            }
        }
        let ranked = commands.enumerated().compactMap { i, c -> (Int, Int, AgentCommand)? in
            guard c.name.first == trigger else { return nil }
            let name = c.name.dropFirst().lowercased()
            if name.hasPrefix(query) { return (0, i, c) }
            if name.contains(query) { return (1, i, c) }
            return c.description.lowercased().contains(query) ? (2, i, c) : nil
        }
        return ranked.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.prefix(limit).map { _, _, c in
            Suggestion(insert: c.name, title: c.name, detail: c.description,
                       icon: c.kind == "skill" ? "sparkles" : c.kind == "builtin" ? "command" : "doc.text")
        }
    }

    /// The first `@NAME` in `text` that names one of `zurs`, and the text without it. A file or
    /// folder of that name at the top of the chat's folder (`files`) keeps it a file mention.
    public static func zurTag(_ text: String, zurs: [String], files: [String]) -> (zur: String, text: String)? {
        let words = text.split(separator: " ", omittingEmptySubsequences: false)
        guard let i = words.firstIndex(where: { w in
            guard w.first == "@" else { return false }
            let name = String(w.dropFirst())
            return zurs.contains(name) && !files.contains(name) && !files.contains(name + "/")
        }) else { return nil }
        let rest = (words[..<i] + words[(i + 1)...]).joined(separator: " ")
        return (String(words[i].dropFirst()), rest.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The draft with its last word replaced by the suggestion, ready for more text.
    public static func accept(_ s: Suggestion, in draft: String) -> String {
        guard let word = token(draft) else { return draft }
        return String(draft[..<word.startIndex]) + s.insert + (s.insert.hasSuffix("/") ? "" : " ")
    }
}

/// An agent's commands and a folder's files, loaded through zurafa-orch and kept for a while.
@MainActor public final class CompletionCatalog: ObservableObject {
    private let run: ([String]) async -> Data?
    /// Runs zurafa-orch with arguments and gives its output; set once by the host.
    public static var run: ([String]) async -> Data? = { _ in nil }
    public static let shared = CompletionCatalog { await run($0) }

    @Published private var commandLists: [String: [AgentCommand]] = [:]
    @Published private var fileLists: [String: [String]] = [:]
    private var loaded: [String: Date] = [:]

    public init(run: @escaping ([String]) async -> Data?) { self.run = run }

    public func commands(_ agent: String, in dir: String) -> [AgentCommand] {
        let key = "commands \(agent) \(dir)"
        refresh(key) { [run] in
            guard let list = await run(["commands", agent, "--cwd", dir]).flatMap({ try? JSONDecoder().decode([AgentCommand].self, from: $0) }) else {
                self.loaded[key] = nil // failed: ask again on the next keystroke
                return
            }
            self.commandLists[key] = list
        }
        return commandLists[key] ?? []
    }

    public func files(in dir: String) -> [String] {
        let key = "files \(dir)"
        refresh(key) { [run] in
            guard let list = await run(["files", "--cwd", dir]).flatMap({ try? JSONDecoder().decode([String].self, from: $0) }) else {
                self.loaded[key] = nil
                return
            }
            self.fileLists[key] = list
        }
        return fileLists[key] ?? []
    }

    /// Loads once, then again when asked after half a minute, so new files and skills turn up.
    private func refresh(_ key: String, load: @escaping () async -> Void) {
        if let at = loaded[key], Date().timeIntervalSince(at) < 30 { return }
        loaded[key] = Date()
        Task { await load() }
    }
}

/// An agent's Markdown as blocks, each drawn as native text: much faster than a full Markdown view tree,
/// which a long chat lays out by the hundred. Inline styling stays with `AttributedString(markdown:)`.
public enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case list([ListItem])
    case quote(String)
    case code(language: String, text: String)
    case table([[String]])
    case rule

    /// Code and tables take the history's whole width; text keeps to the reading measure.
    public var wide: Bool {
        switch self { case .code, .table: true; default: false }
    }

    public struct ListItem: Equatable {
        public let marker: String
        public let text: String
        public let depth: Int
    }

    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = [], lines = markdown.components(separatedBy: "\n")[...], para: [String] = []
        func flush() { if !para.isEmpty { out.append(.paragraph(para.joined(separator: " "))); para = [] } }
        while let line = lines.popFirst() {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") || t.hasPrefix("~~~") {
                flush()
                let fence = String(t.prefix(3)), language = t.dropFirst(3).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                while let l = lines.popFirst(), !l.trimmingCharacters(in: .whitespaces).hasPrefix(fence) { code.append(l) }
                out.append(.code(language: language, text: code.joined(separator: "\n")))
            } else if t.isEmpty {
                flush()
            } else if let level = heading(t) {
                flush()
                out.append(.heading(level: level, text: t.dropFirst(level).trimmingCharacters(in: .whitespaces)))
            } else if t.count >= 3, Set(t).count == 1, "-*_".contains(t.first!) {
                flush()
                out.append(.rule)
            } else if t.hasPrefix("|"), let next = lines.first?.trimmingCharacters(in: .whitespaces), next.hasPrefix("|"), next.allSatisfy({ "|-: ".contains($0) }) {
                flush()
                var rows = [cells(t)]
                lines.removeFirst()
                while let l = lines.first?.trimmingCharacters(in: .whitespaces), l.hasPrefix("|") { rows.append(cells(l)); lines.removeFirst() }
                out.append(.table(rows))
            } else if t.hasPrefix(">") {
                flush()
                var quote = [String(t.dropFirst()).trimmingCharacters(in: .whitespaces)]
                while let l = lines.first?.trimmingCharacters(in: .whitespaces), l.hasPrefix(">") { quote.append(String(l.dropFirst()).trimmingCharacters(in: .whitespaces)); lines.removeFirst() }
                out.append(.quote(quote.joined(separator: " ")))
            } else if let item = listItem(line) {
                flush()
                var items = [item]
                while let l = lines.first, !l.trimmingCharacters(in: .whitespaces).isEmpty {
                    if let next = listItem(l) { items.append(next) }
                    else if l.first == " " || l.first == "\t" {
                        // A wrapped line of the item above.
                        let last = items.removeLast()
                        items.append(ListItem(marker: last.marker, text: last.text + " " + l.trimmingCharacters(in: .whitespaces), depth: last.depth))
                    } else { break }
                    lines.removeFirst()
                }
                out.append(.list(items))
            } else {
                para.append(t)
            }
        }
        flush()
        return out
    }

    private static func heading(_ t: String) -> Int? {
        let n = t.prefix(while: { $0 == "#" }).count
        return (1...6).contains(n) && t.dropFirst(n).first == " " ? n : nil
    }

    private static func cells(_ row: String) -> [String] {
        var r = row
        if r.hasPrefix("|") { r.removeFirst() }
        if r.hasSuffix("|") { r.removeLast() }
        return r.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func listItem(_ line: String) -> ListItem? {
        let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
        let rest = line.dropFirst(indent)
        guard let space = rest.firstIndex(of: " ") else { return nil }
        let marker = String(rest[..<space])
        let bullet = ["-", "*", "+"].contains(marker)
        let numbered = marker.count > 1 && (marker.hasSuffix(".") || marker.hasSuffix(")")) && marker.dropLast().allSatisfy(\.isNumber)
        guard bullet || numbered else { return nil }
        return ListItem(marker: bullet ? "•" : marker, text: rest[space...].trimmingCharacters(in: .whitespaces), depth: indent / 2)
    }
}
