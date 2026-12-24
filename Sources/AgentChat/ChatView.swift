#if os(macOS)
import ImageIO
import QuickLook
import SwiftUI

/// An agent pane's conversation as a chat, laid out like Monocode: the user's message in a bubble on the
/// right, the work folded into one "Claude worked for 1m 56s" line, the answer as plain text. The agent
/// keeps running in its terminal underneath.
public struct ChatView: View {
    let agent: ChatAgent
    let focused: Bool
    let host: ChatHost
    @ObservedObject var feed: ChatFeed
    @Environment(\.chatZurs) private var zurs
    @State private var draft = ""
    /// What the chips changed, shown until the transcript catches up.
    @State private var changed = AgentSettings()
    @State private var problem: String?
    /// Questions answered here, hidden until the agent's transcript shows the answer.
    @State private var answered: Set<String> = []
    @FocusState private var composing: Bool
    /// Auto mode's first press on the approval card, waiting for the second.
    @State private var approvalPress = ChatPress()
    /// The prompt whose card ⌘⇧Y gave the keyboard: it goes when the card's focus does, and never carries over
    /// to another prompt.
    @State private var armedPrompt: String?
    @FocusState private var cardFocus: Bool
    /// Whether new lines scroll the chat: true until the reader scrolls up, again once they are back at the bottom.
    @State private var pinned = true
    @State private var scrolled = false
    /// How many of the newest turns are laid out; a tab switch builds a new chat, so a long one stays cheap to open.
    @State private var shown = ChatView.page
    static let page = 30
    /// The feed is reading older lines; the button waits for it.
    @State private var paging = false
    /// When the agent last stopped: its turn stays live until the answer is read, or `ChatLog.hold` passed.
    @State private var endedAt: Date?
    /// When the last turn stopped being live, so its work folds after the answer grew in.
    @State private var answeredAt: Date?
    /// The answer the next message replies to: its quote shows in the composer and goes ahead of the message.
    @State private var replyTo: ChatItem?
    /// Whether the reader follows the chat, for answers being uncovered.
    @StateObject private var following = ChatFollowing()

    public init(agent: ChatAgent, focused: Bool, host: ChatHost, feed: ChatFeed) {
        (self.agent, self.focused, self.host, self.feed) = (agent, focused, host, feed)
    }

    /// With a reply already started (shots).
    init(agent: ChatAgent, focused: Bool, host: ChatHost, feed: ChatFeed, replyTo: ChatItem?) {
        self.init(agent: agent, focused: focused, host: host, feed: feed)
        _replyTo = State(initialValue: replyTo)
    }

    public var body: some View {
        let m = agent, live = m.live
        let held = feed.log.liveForChat(state: live, endedAt: endedAt)
        let turns = feed.turns(live: held)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                if let problem = feed.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary).font(.callout)
                }
                if live && turns.isEmpty {
                    FoldLine(agent: m, title: ("\(m.name) working…", nil, ""), live: true, open: .constant(false), expandable: false)
                }
            }
            .padding(.horizontal, 16).padding(.top, feed.problem != nil || (live && turns.isEmpty) ? 16 : 0)
            .frame(maxWidth: ChatView.logWidth).frame(maxWidth: .infinity, alignment: .leading)
            ChatList(turns: Array(turns.enumerated()).suffix(shown).map { i, turn in
                         TurnView(turn: turn, agent: m, live: held && i == turns.count - 1, last: i == turns.count - 1,
                                  answered: i == turns.count - 1 ? answeredAt : nil)
                     },
                     earlier: turns.count > shown || feed.hasEarlier ? { earlier(of: turns.count) } : nil,
                     feed: feed, open: host.open, pinned: $pinned, scrolled: $scrolled)
                .environment(\.chatFollowing, following)
                .environment(\.chatReply, { replyTo = $0; composing = true })
                .overlay {
                    if turns.isEmpty, !live, feed.problem == nil, feed.log.statusOnly {
                        ContentUnavailableView {
                            Label("No Messages to Show", systemImage: "bubble.left.and.bubble.right")
                        } description: {
                            Text(ChatLog.statusOnlyNote)
                        } actions: {
                            Button("Show Terminal") { host.showTerminal() }
                        }
                    }
                }
            Group {
                if live, let asked = feed.log.items.last(where: { !$0.questions.isEmpty && $0.result == nil }), !answered.contains(asked.id) {
                    QuestionCard(questions: asked.questions) { answers in
                        answered.insert(asked.id)
                        host.press(AgentQuestion.keys(for: asked.questions, answers: answers))
                    } skip: {
                        answered.insert(asked.id)
                        host.press(["\u{1b}"])
                    }
                    .id(asked.id)
                } else if m.state == .blocked { blocked(m) }
                composer(m)
                ComposerFooter(dir: m.dir ?? NSHomeDirectory(), working: live, usage: feed.log.usage) {
                    Label(m.dir.map { URL(fileURLWithPath: $0).lastPathComponent } ?? m.folder, systemImage: "folder").help(m.dir ?? m.folder)
                    if let problem { Text(problem).foregroundStyle(.red).lineLimit(1).help(problem) }
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: ChatView.composerWidth).frame(maxWidth: .infinity)
            .padding(.bottom, 10)
        }
        .preference(key: ChatScrolled.self, value: scrolled)
        .onAppear {
            if focused { composing = true }
        }
        .onChange(of: focused) { if focused { composing = true } }
        .onChange(of: pinned, initial: true) { following.on = pinned }
        .onChange(of: live) { was, now in endedAt = was && !now ? Date() : nil }
        .onChange(of: held) { was, now in answeredAt = was && !now ? Date() : nil }
        // Ends the hold of a turn that stopped without an answer (Esc, an error, a last tool call) even if nothing else redraws.
        .task(id: endedAt) {
            guard endedAt != nil else { return }
            try? await Task.sleep(for: .seconds(ChatLog.hold))
            if !Task.isCancelled { endedAt = nil }
        }
        .onChange(of: agent.state == .blocked && agent.asksPermission ? agent.permission?.prompt : nil) { promptChanged(to: $1) }
    }

    /// Shows a page more of older turns, once those loaded run out after the feed read older lines.
    private func earlier(of count: Int) {
        guard !paging else { return }
        paging = true
        Task {
            shown = await ChatView.earlier(shown: shown, of: count, feed: feed)
            paging = false
        }
    }

    static func earlier(shown: Int, of count: Int, feed: ChatFeed) async -> Int {
        if count <= shown { await feed.earlier() }
        return shown + page
    }

    /// The history's column: a wide pane centers the chat instead of stretching lines. Code and tables use all of it.
    public static let logWidth: CGFloat = 1120
    /// The composer's column, narrower than the history.
    public static let composerWidth: CGFloat = 760
    /// The longest line of an answer's text.
    public static let measure: CGFloat = 660

    /// The agent waits on a person: a permission prompt can be answered here; anything else in the terminal.
    @ViewBuilder private func blocked(_ m: ChatAgent) -> some View {
        if m.asksPermission, let p = m.permission {
            let armed = armedPrompt == p.prompt
            ChatApprovalCard(permission: p, message: m.message, armed: armed, answer: { answer($0, p) }, showTerminal: host.showTerminal, press: $approvalPress)
                // Focusable only once ⌘⇧Y armed it for this prompt: a click, a redraw or a new prompt never brings the keyboard here.
                .focusable(armed)
                .focusEffectDisabled()
                .focused($cardFocus)
                .onKeyPress(phases: .down) { approvalKey($0, p) }
                .onChange(of: cardFocus) { if !cardFocus { armedPrompt = nil } }
                .background {
                    // ⇧⌘Y from the message box or the card: the keyboard to the card.
                    if composing || cardFocus, !p.options.isEmpty {
                        Button("Answer the Approval") { armCard(p.prompt) }.keyboardShortcut("y", modifiers: [.command, .shift])
                            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
                    }
                }
                .id(p.prompt)
        } else { waiting(m) }
    }

    private func armCard(_ prompt: String) {
        armedPrompt = prompt
        DispatchQueue.main.async { cardFocus = true } // once the card is focusable
    }

    /// Another prompt (or none) replaced the armed one: the keyboard goes back to the message box, and ⌘⇧Y must
    /// arm the new card itself.
    private func promptChanged(to prompt: String?) {
        guard let armed = armedPrompt, armed != prompt else { return }
        armedPrompt = nil
        cardFocus = false
        composing = true
    }

    /// Answers `p` with an option's number or "no"; then the keyboard goes back to the message box.
    private func answer(_ key: String, _ p: ChatPermission) {
        if let answerOption = host.answerOption { answerOption(key, p.prompt) }
        else if key == "1" || key == "no" { host.answerPermission(key == "1") }
        armedPrompt = nil
        composing = true
    }

    /// The card's keys, only while ⌘⇧Y armed it (ChatApprovalKey). Esc without a menu gives the keyboard back.
    private func approvalKey(_ press: KeyPress, _ p: ChatPermission) -> KeyPress.Result {
        // Armed for this very prompt: never for one that replaced it under the keyboard.
        guard armedPrompt == p.prompt else { return .ignored }
        let key = ChatApprovalKey.of(characters: press.characters, escape: press.key == .escape, isReturn: press.key == .return,
                                     command: press.modifiers.contains(.command), otherModifiers: !press.modifiers.isDisjoint(with: [.control, .option]),
                                     armed: true, labels: p.options)
        switch key {
        case nil:
            if press.key == .escape { armedPrompt = nil; composing = true; return .handled }
            return .ignored
        case .no: answer("no", p)
        case let .option(n): if let pick = approvalPress.press(n, labels: p.options) { answer(String(pick), p) }
        }
        return .handled
    }

    /// Waiting on something only the terminal can answer, or a host that gives no prompt's menu.
    private func waiting(_ m: ChatAgent) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            Text(m.message ?? "Waiting for you").lineLimit(2)
            Spacer(minLength: 0)
            if m.asksPermission {
                // No default action: plain Return in the message box never approves.
                Button("Deny") { host.answerPermission(false) }
                Button("Allow") { host.answerPermission(true) }
            } else {
                Button("Answer in Terminal") { host.showTerminal() }
            }
        }
        .font(.system(size: 12))
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.bottom, 8)
    }

    private func composer(_ m: ChatAgent) -> some View {
        var settings = feed.log.settings
        settings.merge(changed)
        let quote = replyTo.map { a in
            QuoteChip(title: "\(m.name) \(ReplyQuote.time(a.at))", snippet: ReplyQuote.snippet(a.text), color: agentColor(m, avatar: nil)) { replyTo = nil }
        }
        return Composer(draft: $draft, focus: $composing, agent: m.id, dir: m.dir ?? NSHomeDirectory(), upload: host.upload, quote: quote, send: send) {
            // Only Claude Code takes these while it runs; the others show what they started with.
            AgentControls(agent: m.id, settings: settings, change: m.id == "claude" && host.change != nil ? apply : nil, attach: attach)
        }
    }

    private func apply(_ s: AgentSettings) {
        let before = changed
        changed.merge(s)
        problem = nil
        Task {
            if await host.change?(s) != true {
                changed = before
                problem = "Could not change that in this session"
            }
        }
    }

    private func attach(_ urls: [URL]) {
        guard let upload = host.upload else { return mention(urls.map(\.path)) }
        // A remote agent can't read this Mac's files: each is copied to its host first.
        Task {
            var paths: [String] = []
            for url in urls {
                do { paths.append(try await upload(url)) } catch { problem = error.localizedDescription }
            }
            mention(paths)
        }
    }

    private func mention(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        draft += (draft.isEmpty || draft.hasSuffix(" ") ? "" : " ") + paths.map { "@" + $0 }.joined(separator: " ") + " "
    }

    private func send() {
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // "@NAME" of a Zur puts this chat in its crew; the rest goes to the agent.
        if let join = host.joinZur, let dir = agent.dir,
           let tag = Completion.zurTag(text, zurs: zurs.map(\.name), files: CompletionCatalog.shared.files(in: dir)) {
            join(tag.zur)
            text = tag.text
            draft = ""
            guard !text.isEmpty else { return }
        }
        if let a = replyTo { text = ReplyQuote.message(text, replyingTo: a.text, at: a.at) }
        host.send(text)
        feed.log.sent(text)
        draft = ""
        replyTo = nil
        pinned = true
    }
}

/// The agent's questions, one at a time, with its options to pick: answered in its terminal for you.
private struct QuestionCard: View {
    let questions: [AgentQuestion]
    let answer: ([AgentQuestion.Answer]) -> Void
    let skip: () -> Void
    @State private var answers: [AgentQuestion.Answer] = []
    @State private var picks: Set<Int> = []
    @State private var typing = false
    @State private var other = ""

    var body: some View {
        let q = questions[answers.count]
        let last = answers.count == questions.count - 1
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label(q.header.isEmpty ? "Question" : q.header, systemImage: "bubble.left.and.text.bubble.right")
                if questions.count > 1 { Text("\(answers.count + 1) of \(questions.count)").foregroundStyle(.tertiary) }
                Spacer(minLength: 0)
                Button("Skip", action: skip).buttonStyle(.plain).help("Dismiss the question (Esc in the terminal)")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            Text(q.question).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            ForEach(q.options.indices, id: \.self) { i in
                option(q.options[i].label, detail: q.options[i].detail, on: picks.contains(i), multiple: q.multiple) {
                    if q.multiple {
                        if picks.remove(i) == nil { picks.insert(i) }
                    } else {
                        picks = [i]
                        typing = false
                    }
                }
            }
            if !q.multiple {
                option("Other", detail: "", on: typing, multiple: false) { typing = true; picks = [] }
                if typing {
                    TextField("Your answer", text: $other).textFieldStyle(.roundedBorder).onSubmit { next(q) }
                }
            }
            HStack {
                Spacer()
                Button(last ? "Submit" : "Continue") { next(q) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(typing ? other.trimmingCharacters(in: .whitespaces).isEmpty : picks.isEmpty)
            }
        }
        .padding(12)
        .background(Theme.paneStroke.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.bottom, 8)
    }

    private func option(_ title: String, detail: String, on: Bool, multiple: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: multiple ? (on ? "checkmark.square.fill" : "square") : (on ? "largecircle.fill.circle" : "circle"))
                    .foregroundStyle(on ? Theme.accent : Theme.inkSoft)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.ink)
                    if !detail.isEmpty { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? Theme.accent : Theme.paneStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func next(_ q: AgentQuestion) {
        let given: AgentQuestion.Answer = typing ? .other(other) : .picks(picks.sorted())
        // The last answer isn't kept: the card still draws until it goes, and reads questions[answers.count].
        if answers.count + 1 == questions.count { return answer(answers + [given]) }
        answers.append(given)
        picks = []
        typing = false
        other = ""
    }
}

/// A Zur's picture, round; it bobs gently while the Zur works.
struct ChatPhoto: View {
    let image: NSImage
    let working: Bool
    var body: some View {
        let face = Image(nsImage: image).resizable().scaledToFill().clipShape(Circle())
        if working {
            PhaseAnimator([0.0, -2.0]) { y in face.offset(y: y) } animation: { _ in .easeInOut(duration: 0.5) }
        } else {
            face
        }
    }
}

extension EnvironmentValues {
    /// Set on a Zur's chat: its turns show this picture in place of the agent's glyph, also while it works.
    @Entry public var chatPhoto: NSImage?
    /// The Zurs a chat may join, suggested under "@" and taken out of what is sent ("@NAME").
    @Entry public var chatZurs: [ChatZur] = []
    /// The Zurs whose faces their notes in the chat show, besides `chatZurs`; a note from anyone else shows a dot.
    @Entry public var chatFaces: [ChatZur] = []
    /// Shows a pane by its id ("t7"): an approval note's Review. Nil: no Review.
    @Entry public var chatOpenPane: ((String) -> Void)?
}

/// The agent's brand mark in its brand color.
struct AgentGlyph: View {
    let icon: ChatIcon
    var body: some View {
        (icon.image.map { Image(nsImage: $0) } ?? Image(systemName: icon.symbol)).resizable().scaledToFit()
            .foregroundStyle(icon.color.map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) } ?? Theme.ink)
    }
}

/// Equatable so a new transcript line rebuilds only the turn it changed, not every turn on screen.
public struct TurnView: View, Equatable {
    let turn: ChatTurn
    let agent: ChatAgent
    let live: Bool
    let last: Bool
    /// When the turn stopped being live: its work folds only after the answer grew in (`FoldAfter`).
    let answered: Date?
    /// The theme's ink when made, so a theme change still redraws turns that didn't change.
    private let ink = Theme.ink
    /// Open from the start (shots); nil folds as usual.
    var opened: Bool?
    @State private var open: Bool?
    /// Redraws when the fold after the answer starts and ends.
    @State private var tick = 0
    @Environment(\.pixelAvatar) private var avatar
    @Environment(\.chatPhoto) private var photo
    @Environment(\.accessibilityReduceMotion) private var still

    /// A finished turn shows only the agent's name and glyph from its pane; the live one also its status.
    public static func == (a: Self, b: Self) -> Bool {
        a.turn == b.turn && a.agent.dir == b.agent.dir && a.live == b.live && a.last == b.last && a.answered == b.answered && a.ink == b.ink
            && a.agent.icon == b.agent.icon && a.agent.name == b.agent.name
            && (!a.live || (a.agent.state == b.agent.state && a.agent.message == b.agent.message))
    }

    public init(turn: ChatTurn, agent: ChatAgent, live: Bool, last: Bool, answered: Date? = nil) {
        (self.turn, self.agent, self.live, self.last, self.answered) = (turn, agent, live, last, answered)
    }

    public var body: some View {
        // The work shows while the agent is on it, and folds away once it answered, after the answer grew in.
        let _ = tick
        let after = live ? .none : FoldAfter.phase(answered, still: still)
        let shown = open ?? opened ?? (live || after == .held)
        VStack(alignment: .leading, spacing: 8) {
            let steps = turn.steps
            ForEach(Array(turn.notes.enumerated()), id: \.offset) { _, note in
                switch note.kind {
                case .note: if !note.inFold { NoteRow(note: note, at: turn.start) }
                case .summary: SummaryLine(text: note.text)
                case .user:
                    UserBubble(text: note.text, images: note.images)
                        .transition(.rise.animation(ChatMotion.ease(ChatMotion.user)))
                }
            }
            // With an avatar (Hermes) or a picture (a Zur) every answer shows it, work or not.
            if live || !steps.isEmpty || ((avatar != nil || photo != nil) && turn.answer != nil) {
                // The work hangs under its line, spacing included, so a fold leaves nothing behind.
                VStack(alignment: .leading, spacing: 0) {
                    FoldLine(agent: agent, title: turn.foldTitle(agent.name), badge: turn.joinedLabel, live: live, start: turn.start,
                             open: Binding(get: { shown }, set: { open = $0 }), expandable: !steps.isEmpty)
                    if shown || (open == nil && after == .folding) {
                        // Folded frame by frame, so the chat's bottom anchor follows it.
                        Collapse(shown: shown ? 1 : 0) {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                                    // The agent's words fade in on their own (WorkRow); tool calls too.
                                    WorkStep(step: step, live: live).equatable()
                                        .transition(step.isTools ? .opacity.animation(ChatMotion.ease(ChatMotion.step)) : .identity)
                                        .padding(.leading, 20).padding(.bottom, 12)
                                        .background(alignment: .topLeading) { Rail(tail: i == steps.count - 1).stroke(Theme.ink.opacity(0.16)) }
                                }
                            }
                            .padding(.top, 8)
                        }
                        .clipped()
                        .opacity(shown ? 1 : 0)
                    }
                }
            }
            let color = agentColor(agent, avatar: avatar)
            if let answer = turn.answer {
                // No bubble: the answer hangs off the fold line's thread, which ends in a dot at its actions (B3), and a new
                // one is uncovered block by block as the line grows with it (A1).
                AnswerThread(id: answer.id, since: shownSince(answer.arrived, answered), color: color, top: shown || !(live || !steps.isEmpty || ((avatar != nil || photo != nil) && turn.answer != nil)) ? 0 : 4) {
                    ChatMarkdown(text: answer.text, ink: Theme.ink, size: 12.5, measure: ChatView.measure, thread: true).equatable()
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } bar: {
                    AnswerBar(answer: answer, tokens: turn.tokens, took: turn.took, color: color)
                }
            }
            else if live {
                // Where the answer will be, so the chat doesn't jump when it comes: the dot breathes while the agent works,
                // and turns to a hollow yellow ring while it waits on the user.
                ThreadPending(color: color, waiting: agent.state == .blocked, top: shown || !(live || !steps.isEmpty || ((avatar != nil || photo != nil) && turn.answer != nil)) ? 0 : 4)
                    .transition(.opacity.animation(ChatMotion.ease(ChatMotion.step)))
            }
            let changed = turn.changedFiles
            if !changed.isEmpty { ChangedFiles(files: changed, dir: agent.dir) }
        }
        // The answer takes the bubble's place, also when only the agent's state changed; the work folds after it.
        .animation(still ? nil : ChatMotion.ease(ChatMotion.morph), value: live)
        .task(id: answered) { await FoldAfter.run(answered, still: still) { tick += 1 } }
    }
}

/// The thread's color: the Zur's or Hermes' pixel color, else the agent's brand color, else the ink.
func agentColor(_ agent: ChatAgent, avatar: (avatar: String, color: String)?) -> Color {
    let rgb = avatar.map { UInt32(PixelAvatar.rgb($0.color)) } ?? agent.icon.color
    return rgb.map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) } ?? Theme.ink
}

/// Under an answer: copy, thumbs up (kept on this Mac only), reply, and what the turn cost in tokens.
struct AnswerBar: View {
    let answer: ChatItem
    let tokens: TurnTokens?
    let took: String?
    let color: Color
    @ObservedObject private var reactions = ChatReactions.shared
    @Environment(\.chatReply) private var reply
    @State private var copied = false

    var body: some View {
        let liked = reactions[answer.id] == "👍"
        HStack(spacing: 2) {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(answer.text, forType: .string)
                copied = true
            } label: { Label("Copy", systemImage: "doc.on.doc") }
                .help("Copy the answer")
            Button { reactions.toggle("👍", on: answer.id) } label: {
                Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup").foregroundStyle(liked ? color : Theme.inkSoft)
            }
                .help(liked ? "Remove thumbs up" : "Thumbs up (kept on this Mac)")
                .accessibilityLabel("Thumbs up")
                .accessibilityAddTraits(liked ? .isSelected : [])
            if let reply {
                Button { reply(answer) } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                    .help("Reply to this answer")
            }
            Spacer(minLength: 8)
            if let tokens {
                Text(tokens.label).font(.system(size: 10.5, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .help(tokens.detail(took: took))
            }
        }
        .buttonStyle(BarButton())
        .font(.system(size: 11))
        .foregroundStyle(Theme.inkSoft)
        .frame(height: 24)
        .overlay(alignment: .bottomLeading) {
            if copied {
                Text("Copied").font(.system(size: 11)).foregroundStyle(Theme.background)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .offset(y: -28)
                    .transition(.opacity)
                    .task { try? await Task.sleep(for: .seconds(1.2)); withAnimation { copied = false } }
            }
        }
    }
}

/// A plain button with a soft fill under the pointer, darker and a little smaller while pressed.
private struct BarButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration) }
    private struct Styled: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            configuration.label
                .labelStyle(BarLabel())
                .padding(.horizontal, 7).padding(.vertical, 3)
                .foregroundStyle(hover ? Theme.ink : Theme.inkSoft)
                .background(Theme.ink.opacity(configuration.isPressed ? 0.14 : hover ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

private struct BarLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}



/// "Claude worked for 1m 56s": the folded work of a turn. While the agent runs, Zurafa's star turns in
/// place of its glyph and a shimmer runs over its clock; when it answers, the star bursts back into the glyph.
private struct FoldLine: View {
    let agent: ChatAgent
    /// Around the face of the agent whose note started the turn, if one did (`ChatTurn.foldTitle`).
    let title: (head: String, from: String?, tail: String)
    /// "+1 report": turns joined to this one.
    var badge: String?
    let live: Bool
    var start: Date?
    @Binding var open: Bool
    let expandable: Bool
    @State private var hover = false
    @State private var finished = 0
    @Environment(\.pixelAvatar) private var avatar
    @Environment(\.chatPhoto) private var photo
    @Environment(\.chatZurs) private var zurs
    @Environment(\.chatFaces) private var faces

    var body: some View {
        Button { if expandable { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } } label: {
            HStack(spacing: 6) {
                ZStack {
                    Group {
                        if let photo {
                            ChatPhoto(image: photo, working: live)
                        } else if live {
                            WorkingStar(waiting: agent.state == .blocked).transition(.scale(scale: 0.3).combined(with: .opacity))
                        } else {
                            Group {
                                if let avatar { PixelAvatarView(avatar: avatar.avatar, color: avatar.color) } else { AgentGlyph(icon: agent.icon) }
                            }
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                        }
                    }
                    .opacity(open || (expandable && hover) ? 0 : 1)
                    SparkleBurst(trigger: finished)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .foregroundStyle(Theme.ink.opacity(0.45))
                        .opacity(open || (expandable && hover) ? 1 : 0)
                }
                .frame(width: photo == nil ? 14 : 20, height: photo == nil ? 14 : 20)
                .animation(.spring(duration: 0.4, bounce: 0.15), value: live)
                if live {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(liveTitle(ctx.date)).foregroundStyle(Theme.ink.opacity(0.6)).contentTransition(.numericText())
                    }
                    .shimmer()
                } else {
                    HStack(spacing: 4) {
                        Text(title.head)
                        if let from = title.from {
                            NoteFace(name: from, pixel: ChatZur.sender(from, in: faces + zurs).map { ($0.avatar, $0.color) }).frame(width: 13, height: 13)
                            Text(from + title.tail)
                        }
                        if let badge {
                            Text(badge).font(.system(size: 10.5)).padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Theme.ink.opacity(0.08), in: Capsule())
                        }
                    }
                    .foregroundStyle(Theme.ink.opacity(hover && expandable ? 0.8 : 0.5))
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .onChange(of: live) { was, now in if was && !now { finished += 1 } }
    }

    private func liveTitle(_ now: Date) -> String {
        if agent.state == .blocked { return agent.message ?? "Waiting for you" }
        guard let start else { return "\(agent.name) working…" }
        return "\(agent.name) working for \(duration(now.timeIntervalSince(start)))"
    }
}

/// The files a turn changed, with their line counts; a click opens one in the preview.
private struct ChangedFiles: View {
    let files: [ChatTurn.FileChange]
    let dir: String?
    @Environment(\.openChatFile) private var open

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(files.count == 1 ? "1 file changed" : "\(files.count) files changed").foregroundStyle(.secondary)
                Counts(added: files.map(\.added).reduce(0, +), removed: files.map(\.removed).reduce(0, +))
            }
            .font(.system(size: 11))
            .padding(.horizontal, 10).padding(.vertical, 7)
            ForEach(files, id: \.path) { file in
                Divider().opacity(0.5)
                FileRow(file: file, shown: shown(file.path)) { open(absolute(file.path)) }
            }
        }
        .overlay(shape.strokeBorder(Theme.paneStroke, lineWidth: 1))
        .clipShape(shape)
    }

    /// The path under the pane's folder, as the agent works in it. Case-blind: a shell can be in
    /// ~/projects/zurafa while the agent writes ~/Projects/Zurafa, the same folder on macOS.
    private func shown(_ path: String) -> String {
        guard let dir, let under = path.range(of: dir + "/", options: [.anchored, .caseInsensitive]) else { return path }
        return String(path[under.upperBound...])
    }

    private func absolute(_ path: String) -> String {
        path.hasPrefix("/") || dir == nil ? path : dir! + "/" + path
    }

    private struct FileRow: View {
        let file: ChatTurn.FileChange
        let shown: String
        let open: () -> Void
        @State private var hover = false

        var body: some View {
            Button(action: open) {
                HStack(spacing: 6) {
                    Image(systemName: "doc").foregroundStyle(.secondary)
                    Text(shown).lineLimit(1).truncationMode(.head).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    Counts(added: file.added, removed: file.removed)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Theme.ink.opacity(hover ? 0.06 : 0))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help("Open \(file.path)")
        }
    }

    private struct Counts: View {
        let added: Int, removed: Int
        var body: some View {
            HStack(spacing: 4) {
                Text("+\(added)").foregroundStyle(.green)
                Text("−\(removed)").foregroundStyle(.red)
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
        }
    }
}

/// The spine the work hangs off, with a curved branch into each row.
private struct Rail: Shape {
    let tail: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 7, y: 0))
        p.addLine(to: CGPoint(x: 7, y: tail ? 4 : r.maxY))
        p.move(to: CGPoint(x: 7, y: 4))
        p.addQuadCurve(to: CGPoint(x: 14, y: 10), control: CGPoint(x: 7, y: 10))
        return p
    }
}

private struct UserBubble: View {
    let text: String
    var images: [String] = []
    @State private var looking: URL?
    @Environment(\.chatJump) private var jump
    var body: some View {
        let quote = ReplyQuote.parse(text)
        let text = quote?.rest ?? text
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .leading, spacing: 5) {
                if !images.isEmpty {
                    SentShots(paths: images, width: 200, load: Self.thumb) { looking = URL(fileURLWithPath: $0) }
                        .padding(.horizontal, -8).padding(.top, -3)
                }
                if let quote {
                    Button { jump?(quote.snippet) } label: {
                        Text(quote.snippet).font(.system(size: 11.5)).foregroundStyle(Theme.inkSoft).lineLimit(2)
                            .padding(.horizontal, 8)
                            .overlay(alignment: .leading) { Capsule().fill(Theme.ink.opacity(0.35)).frame(width: 2) }
                    }
                    .buttonStyle(.plain)
                    .help(quote.time.isEmpty ? "Show the answer" : "Show the answer from \(quote.time)")
                }
                if !text.isEmpty { Text(text).font(.system(size: 12)).textSelection(.enabled) }
            }
                .padding(.horizontal, 12).padding(.vertical, 7)
                // One line reads as a pill, more as a rounded card.
                .background(Theme.ink.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(maxWidth: 680, alignment: .trailing)
        }
        .quickLookPreview($looking)
    }

    /// A pasted screenshot from this Mac's temp folder, at most 400 px (the thumbnail at 2x); nil once it is gone.
    /// A remote workspace's pastes are on its host: those show as gone too.
    static func thumb(_ path: String) async -> CGImage? {
        await Task.detached(priority: .utility) {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 400, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
        }.value
    }
}

/// A note another Zur or a crew agent sent: how a turn went as one line, words as a bubble with the sender's face.
/// "NAME@HOST" is the Zur on that host, else any of that name; anyone else (a crew pane) gets an initial.
private struct NoteRow: View {
    let note: UserNote
    let at: Date?
    @Environment(\.chatZurs) private var zurs
    @Environment(\.chatFaces) private var faces
    @Environment(\.chatOpenPane) private var openPane

    var body: some View {
        let zur = ChatZur.sender(note.from, in: faces + zurs)
        let name = noteSender(note.from).name, pixel = zur.map { (avatar: $0.avatar, color: $0.color) }
        if let status = noteStatus(note.text) {
            NoteEvent(name: name, status: status, pixel: pixel, at: at, size: 12,
                      review: status.pane.flatMap { pane in openPane.map { open in { open(pane) } } })
        } else {
            NoteBubble(name: name, text: note.text, pixel: pixel, size: 12)
        }
    }
}

/// A note in the lead's work fold, with the sender's face as `NoteRow` finds it.
private struct FoldNote: View {
    let note: UserNote
    let repeats: Bool
    @Environment(\.chatZurs) private var zurs
    @Environment(\.chatFaces) private var faces
    @Environment(\.chatOpenPane) private var openPane

    var body: some View {
        NoteStep(note: note, repeats: repeats, pixel: ChatZur.sender(note.from, in: faces + zurs).map { ($0.avatar, $0.color) }, size: 12, review: openPane)
    }
}

/// The summary a compacted conversation starts with: a divider that opens on it.
private struct SummaryLine: View {
    let text: String
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.ink.opacity(0.12)).frame(height: 1)
                    Text("Earlier conversation summarized").fixedSize()
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold))
                    Rectangle().fill(Theme.ink.opacity(0.12)).frame(height: 1)
                }
                .font(.system(size: 11)).foregroundStyle(Theme.ink.opacity(0.45))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { ChatMarkdown(text: text, ink: Theme.inkSoft, size: 11.5).textSelection(.enabled) }
        }
    }
}

/// One step of a turn's work: a tool call ("Read  main.rs") that opens on its output, or what the
/// agent said between calls, quieter than its answer.
/// A message at full strength, or a run of calls folded into one line with the call under way below it.
private struct WorkStep: View, Equatable {
    let step: ChatStep
    let live: Bool
    private let ink = Theme.ink
    @State private var open = false

    static func == (a: Self, b: Self) -> Bool { a.step == b.step && a.live == b.live && a.ink == b.ink }

    var body: some View {
        if let note = step.note {
            FoldNote(note: note, repeats: step.repeats)
        } else if step.isTools {
            VStack(alignment: .leading, spacing: 5) {
                Button { open.toggle() } label: {
                    HStack(spacing: 6) {
                        Text(step.summary).foregroundStyle(Theme.ink.opacity(0.5))
                        if step.failed > 0 { Text("· \(step.failed) failed").foregroundStyle(.orange) }
                        Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.35))
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 11.5)).lineLimit(1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(open ? "Hides the steps" : "Shows the steps")
                // Only the call under way while folded; a turn that was stopped has none.
                ForEach(open ? step.items : live ? step.running : []) { WorkRow(item: $0).equatable() }
            }
        } else {
            WorkRow(item: step.items[0]).equatable().padding(.vertical, 2)
        }
    }
}

private struct WorkRow: View, Equatable {
    let item: ChatItem
    private let ink = Theme.ink
    @State private var open = false

    static func == (a: Self, b: Self) -> Bool { a.item == b.item && a.ink == b.ink }

    var body: some View {
        switch item.kind {
        case .tool:
            VStack(alignment: .leading, spacing: 4) {
                Button { open.toggle() } label: {
                    HStack(spacing: 6) {
                        if item.title.isEmpty {
                            Text(item.tool).font(.system(size: 12)).foregroundStyle(Theme.ink.opacity(0.5))
                            target
                        } else {
                            Text(item.title).font(.system(size: 12)).foregroundStyle(Theme.ink.opacity(0.65)).help(item.input)
                        }
                        if !item.edits.isEmpty { DiffCount(edits: item.edits) }
                        if item.result == nil {
                            HopDots()
                        } else if !item.ok {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.orange)
                        }
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open, !item.title.isEmpty {
                    Text(item.input).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.ink.opacity(0.6)).textSelection(.enabled)
                }
                if open, !item.edits.isEmpty {
                    ForEach(Array(item.edits.enumerated()), id: \.offset) { _, edit in EditDiff(edit: edit) }
                }
                // An edit's result only says it worked; its diff is the news, unless it failed.
                if open, let result = item.result, !result.isEmpty, item.edits.isEmpty || !item.ok {
                    ScrollView {
                        Text(result).font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(item.ok ? Theme.ink.opacity(0.7) : .red.opacity(0.8))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                }
            }
        default:
            ChatMarkdown(text: item.text, ink: Theme.ink, size: 12.5).equatable()
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fadeIn(item.arrived)
        }
    }

    /// A file shows by its name in a chip, a command or query as written.
    @ViewBuilder private var target: some View {
        let input = item.input
        if input.hasPrefix("/") && !input.contains(" ") {
            Text(URL(fileURLWithPath: input).lastPathComponent)
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink.opacity(0.75))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                .help(input)
        } else {
            Text(input).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink.opacity(0.8))
                .truncationMode(.tail).help(input)
        }
    }
}

/// "+12 −3": the lines an edit adds and removes.
private struct DiffCount: View {
    let edits: [FileEdit]
    var body: some View {
        let lines = edits.flatMap(\.lines)
        HStack(spacing: 4) {
            Text("+\(lines.filter { $0.mark == .added }.count)").foregroundStyle(.green)
            Text("−\(lines.filter { $0.mark == .removed }.count)").foregroundStyle(.red)
        }
        .font(.system(size: 10, weight: .medium, design: .monospaced))
    }
}

/// An edit as a diff in the file's syntax colors: removed lines on red, added lines on green.
struct EditDiff: View {
    let edit: FileEdit
    /// Long writes show their start; the rest is in the file.
    static let limit = 400
    @Environment(\.colorScheme) private var colorScheme
    @State private var colored: (old: [AttributedString], new: [AttributedString])?

    var body: some View {
        let lines = edit.lines
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.prefix(Self.limit).enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 8) {
                        Text(line.mark == .added ? "+" : line.mark == .removed ? "−" : " ")
                            .foregroundStyle(line.mark == .added ? .green : line.mark == .removed ? .red : .clear)
                        Text(text(line)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 0.5)
                    .background(line.mark == .added ? Color.green.opacity(0.12) : line.mark == .removed ? Color.red.opacity(0.12) : .clear)
                }
                if lines.count > Self.limit {
                    Text("\(lines.count - Self.limit) more lines").foregroundStyle(Theme.ink.opacity(0.45)).padding(8)
                }
            }
            .font(.system(size: 10.5, design: .monospaced))
            .textSelection(.enabled)
            .padding(.vertical, 6)
        }
        .frame(maxHeight: 320)
        .background(Theme.ink.opacity(0.03), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.ink.opacity(0.1)))
        // Highlighted once per edit and theme, not on every redraw of the chat.
        .task(id: colorScheme) {
            let key = diffKey
            guard Memo.diff[key] == nil else { return }
            let code = CodeHighlighter(colorScheme: colorScheme), lang = URL(fileURLWithPath: edit.path).pathExtension.lowercased()
            let edit = edit
            let result = await Task.detached(priority: .userInitiated) { (code.lines(edit.old, language: lang), code.lines(edit.new, language: lang)) }.value
            Memo.diff[key] = result
            colored = result
        }
    }

    private var diffKey: String { "\(colorScheme)\u{0}\(edit.path)\u{0}\(edit.old)\u{0}\(edit.new)" }

    private func text(_ line: FileEdit.Line) -> AttributedString {
        let colored = colored ?? Memo.diff[diffKey]
        let source = line.mark == .removed ? colored?.old : colored?.new
        guard let source, source.indices.contains(line.at) else { return AttributedString(line.text) }
        return source[line.at]
    }
}

/// A chat message's Markdown as native text blocks (see `MarkdownBlock`), rendered again only when its
/// text or colors change.
struct ChatMarkdown: View, Equatable {
    let text: String
    let ink: Color
    let size: CGFloat
    /// The longest line of its text; code and tables take the whole width.
    var measure: CGFloat?
    /// An answer in an `AnswerThread`: its blocks report where they lie, to be uncovered one after another.
    var thread = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Memo.blocks(text) { MarkdownBlock.parse(text) }.enumerated()), id: \.offset) { i, block in
                Group {
                    switch block {
                    case .heading(let level, let t):
                        inline(t).font(.system(size: size * [1.45, 1.25, 1.12, 1.0, 1.0, 1.0][level - 1], weight: .semibold))
                            .padding(.top, level <= 2 ? 6 : 2)
                    case .paragraph(let t):
                        inline(t)
                    case .list(let items):
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(item.marker).foregroundStyle(ink.opacity(0.7)).monospacedDigit()
                                    inline(item.text)
                                }
                                .padding(.leading, CGFloat(item.depth) * 18)
                            }
                        }
                    case .quote(let t):
                        inline(t).foregroundStyle(ink.opacity(0.7))
                            .padding(.leading, 12)
                            .overlay(alignment: .leading) { Rectangle().fill(ink.opacity(0.2)).frame(width: 3) }
                    case .code(let language, let code):
                        CodeCard(language: language, code: code, size: size)
                    case .table(let rows):
                        TableCard(rows: rows, ink: ink, size: size)
                    case .rule:
                        Divider()
                    }
                }
                .frame(maxWidth: block.wide ? nil : measure, alignment: .leading)
                .revealBlock(thread ? i : nil)
            }
        }
        .font(.system(size: size))
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(_ t: String) -> Text {
        Text(Memo.inline(t) { (try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t) })
    }

    static func == (a: Self, b: Self) -> Bool { a.text == b.text && a.ink == b.ink && a.size == b.size && a.measure == b.measure && a.thread == b.thread }
}

/// A fenced code block: its language, a copy button, and the code in its syntax colors.
private struct CodeCard: View {
    let language: String
    let code: String
    let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false
    @State private var colored: AttributedString?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language).font(.system(size: 10)).foregroundStyle(Theme.ink.opacity(0.5))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 11)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.ink.opacity(0.5)).help("Copy the code")
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            Divider()
            ScrollView(.horizontal) {
                Text(colored ?? Memo.code[codeKey] ?? AttributedString(code))
                    .font(.system(size: size * 0.88, design: .monospaced))
                    .fixedSize()
                    .padding(10)
            }
        }
        .background(Theme.ink.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.ink.opacity(0.1)))
        // Off the main thread: a long chat's code blocks would otherwise run highlight.js before it opens.
        .task(id: colorScheme) {
            let key = codeKey
            guard Memo.code[key] == nil else { return }
            let highlighter = CodeHighlighter(colorScheme: colorScheme), code = code, language = language.isEmpty ? nil : language
            let result = await Task.detached(priority: .userInitiated) { highlighter.attributedCode(code, language: language) }.value
            Memo.code[key] = result
            colored = result
        }
    }

    private var codeKey: String { "\(colorScheme)\u{0}\(language)\u{0}\(code)" }
}

/// Parsed and highlighted text kept across view rebuilds: switching tabs re-creates the chat, and parsing
/// every message's Markdown and running highlight.js again on each switch made switching slow.
@MainActor enum Memo {
    static let blocks = Cache<[MarkdownBlock]>()
    static let inline = Cache<AttributedString>()
    static let code = Cache<AttributedString>()
    static let diff = Cache<(old: [AttributedString], new: [AttributedString])>()

    final class Cache<Value> {
        private final class Box { let value: Value; init(_ value: Value) { self.value = value } }
        private let store: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 4000; return c }()
        subscript(key: String) -> Value? {
            get { store.object(forKey: key as NSString)?.value }
            set { if let newValue { store.setObject(Box(newValue), forKey: key as NSString) } else { store.removeObject(forKey: key as NSString) } }
        }
        func callAsFunction(_ key: String, _ make: () -> Value) -> Value {
            if let hit = self[key] { return hit }
            let value = make()
            self[key] = value
            return value
        }
    }
}

/// A Markdown table: the first row as its header, the cells aligned in columns.
private struct TableCard: View {
    let rows: [[String]]
    let ink: Color
    let size: CGFloat

    var body: some View {
        let columns = rows.map(\.count).max() ?? 0
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    GridRow {
                        ForEach(0..<columns, id: \.self) { c in
                            let cell = c < row.count ? row[c] : ""
                            Text((try? AttributedString(markdown: cell)) ?? AttributedString(cell))
                                .fontWeight(r == 0 ? .semibold : .regular)
                        }
                    }
                    if r == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                }
            }
            .padding(10)
        }
        .background(ink.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(ink.opacity(0.1)))
    }
}

/// The chat's input, as in Monocode: the text on top, the agent's chips and the send button under it.
public struct Composer<Chips: View>: View {
    public init(draft: Binding<String>, placeholder: String = "Ask, build, / for commands, @ for references…", focus: FocusState<Bool>.Binding, agent: String = "",
                dir: String? = nil, attached: Binding<[URL]>? = nil, upload: ((URL) async throws -> String)? = nil, quote: QuoteChip? = nil,
                send: @escaping () -> Void, @ViewBuilder chips: () -> Chips) {
        _draft = draft
        (self.placeholder, self.focus, self.agent, self.dir, self.attached, self.send, self.chips) = (placeholder, focus, agent, dir, attached, send, chips())
        (self.upload, self.quote) = (upload, quote)
    }

    /// The answer the message replies to, shown above the text.
    let quote: QuoteChip?

    @Binding var draft: String
    let placeholder: String
    let focus: FocusState<Bool>.Binding
    /// The agent and folder whose commands, skills and files the composer suggests.
    let agent: String
    let dir: String?
    /// Set when the sender takes the images itself, as files rather than @-mentions (Hermes).
    let attached: Binding<[URL]>?
    /// Copies the images to where the agent runs before they're sent (`ChatHost.upload`).
    let upload: ((URL) async throws -> String)?
    @State private var uploading = false
    @State private var uploadProblem: String?
    let send: () -> Void
    let chips: Chips
    @ObservedObject private var catalog = CompletionCatalog.shared
    @Environment(\.chatZurs) private var zurs
    @State private var selected = 0
    /// The word the suggestions were closed for (Esc), so they stay closed until it changes.
    @State private var closed: Substring?
    /// Pasted or dropped images, shown above the text and sent ahead of it.
    @State private var ownImages: [URL] = []
    private var images: Binding<[URL]> { attached ?? $ownImages }
    @State private var pasteMonitor: Any?
    /// Messages sent from here, for the send button's hop.
    @State private var sent = 0

    private var suggestions: [Suggestion] {
        guard let word = Completion.token(draft), word != closed, let dir else { return [] }
        let files = word.first == "@" ? catalog.files(in: dir) : []
        let commands = word.first == "@" || agent.isEmpty ? [] : catalog.commands(agent, in: dir)
        return Completion.suggestions(draft, commands: commands, files: files, zurs: word.first == "@" ? zurs.map(\.name) : [])
    }

    /// The Zur the draft tags, which perches on the composer.
    private var tagged: ChatZur? {
        guard !zurs.isEmpty, let tag = Completion.zurTag(draft, zurs: zurs.map(\.name), files: dir.map { catalog.files(in: $0) } ?? []) else { return nil }
        return zurs.first { $0.name == tag.zur }
    }

    public var body: some View {
        let ready = !uploading && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.wrappedValue.isEmpty)
        let shown = suggestions
        VStack(alignment: .leading, spacing: 12) {
            if let quote { quote.padding(.horizontal, -4).padding(.top, -2).transition(.opacity) }
            if !images.wrappedValue.isEmpty { ImageStrip(images: images).opacity(uploading ? 0.5 : 1) }
            if let uploadProblem { Text(uploadProblem).font(.system(size: 12)).foregroundStyle(.red) }
            TextField(placeholder, text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(1...10)
                .frame(minHeight: 44, alignment: .topLeading)
                .focused(focus)
                .onSubmit(submit)
                .onChange(of: draft) { selected = 0 }
                .onKeyPress(.downArrow) { move(1, in: shown) }
                .onKeyPress(.upArrow) { move(-1, in: shown) }
                .onKeyPress(.tab) { pick(shown, sendingExact: false) }
                .onKeyPress(.return) { pick(shown, sendingExact: true) }
                .onKeyPress(.escape) {
                    guard !shown.isEmpty else { return .ignored }
                    closed = Completion.token(draft)
                    return .handled
                }
            HStack(spacing: 6) {
                chips
                Spacer(minLength: 0)
                Button(action: submit) {
                    Image(systemName: "chevron.up").font(.system(size: 13, weight: .semibold))
                        .symbolEffect(.bounce.up, value: sent)
                        .frame(width: 32, height: 32)
                        .foregroundStyle(Theme.ink.opacity(ready ? 0.9 : 0.4))
                        .background(Theme.ink.opacity(ready ? 0.25 : 0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!ready)
                .help("Send (Return; ⌥Return for a new line)")
            }
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
        .background(Theme.ink.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.ink.opacity(focus.wrappedValue ? 0.2 : 0.1)))
        .overlay(alignment: .topLeading) {
            ZurPerch(zur: tagged).padding(.leading, 18).alignmentGuide(.top) { $0[.bottom] - 1 }
        }
        // Floats above the composer, so the text never moves while the list comes and goes.
        .overlay(alignment: .top) {
            if !shown.isEmpty {
                SuggestionList(items: shown, selected: Binding(get: { min(selected, shown.count - 1) }, set: { selected = $0 }), pick: accept)
                    .alignmentGuide(.top) { $0[.bottom] + 8 }
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
        }
        .animation(.snappy(duration: 0.16), value: shown.isEmpty)
        .animation(.snappy(duration: 0.16), value: images.wrappedValue)
        .animation(.snappy(duration: 0.16), value: quote?.snippet)
        .zIndex(1)
        .dropDestination(for: URL.self) { urls, _ in
            let dropped = urls.filter { NSImage(contentsOf: $0) != nil }
            images.wrappedValue += dropped
            return !dropped.isEmpty
        }
        // The text field takes ⌘V itself and drops images, so an image paste is caught before it.
        .onAppear {
            pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [focus] event in
                guard focus.wrappedValue, event.charactersIgnoringModifiers == "v",
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return event }
                let pasted = ImagePaste.imageFiles()
                guard !pasted.isEmpty else { return event }
                images.wrappedValue += pasted
                return nil
            }
        }
        .onDisappear { pasteMonitor.map(NSEvent.removeMonitor); pasteMonitor = nil }
        // Loaded while the chat opens, so the first "/" or "@" lists at once.
        .task(id: "\(agent) \(dir ?? "")") {
            guard let dir else { return }
            if !agent.isEmpty { _ = catalog.commands(agent, in: dir) }
            _ = catalog.files(in: dir)
        }
    }

    /// Sends the images as @-mentions ahead of the text, the way the attach button adds files.
    private func submit() {
        if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.wrappedValue.isEmpty { sent += 1 }
        if attached == nil, !ownImages.isEmpty {
            if let upload { return uploadThenSend(upload) }
            draft = (ownImages.map { "@" + $0.path } + [draft]).joined(separator: " ")
            ownImages = []
        }
        send()
    }

    /// A remote agent's images go to its host first; one that fails keeps them all here, unsent.
    private func uploadThenSend(_ upload: @escaping (URL) async throws -> String) {
        guard !uploading else { return }
        let files = ownImages
        (uploading, uploadProblem) = (true, nil)
        Task {
            defer { uploading = false }
            var paths: [String] = []
            for file in files {
                do { paths.append(try await upload(file)) } catch { return uploadProblem = error.localizedDescription }
            }
            draft = (paths.map { "@" + $0 } + [draft]).joined(separator: " ")
            ownImages.removeAll { files.contains($0) }
            send()
        }
    }

    private func move(_ by: Int, in shown: [Suggestion]) -> KeyPress.Result {
        guard !shown.isEmpty else { return .ignored }
        selected = (min(selected, shown.count - 1) + by + shown.count) % shown.count
        return .handled
    }

    /// Return on a word that is already the whole command sends it instead of completing it again.
    private func pick(_ shown: [Suggestion], sendingExact: Bool) -> KeyPress.Result {
        guard !shown.isEmpty else { return .ignored }
        let s = shown[min(selected, shown.count - 1)]
        if sendingExact, Completion.token(draft).map(String.init) == s.insert { return .ignored }
        accept(s)
        return .handled
    }

    private func accept(_ s: Suggestion) {
        draft = Completion.accept(s, in: draft)
        focus.wrappedValue = true
    }
}

/// The answer a message replies to, in the composer: a bar in the agent's color, who wrote it when, its first line, and ✕.
public struct QuoteChip: View {
    let title: String
    let snippet: String
    let color: Color
    let remove: () -> Void

    public var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(color).frame(width: 2)
            Text(title).fontWeight(.semibold).foregroundStyle(Theme.ink)
            Text(snippet).foregroundStyle(Theme.inkSoft).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            Button(action: remove) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain).foregroundStyle(Theme.inkSoft).help("Don't reply to this answer")
        }
        .font(.system(size: 11.5))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// The images going with the next message, as thumbnails above the composer's text.
private struct ImageStrip: View {
    @Binding var images: [URL]
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(images, id: \.self) { url in
                    ImageThumb(url: url) { images.removeAll { $0 == url } }
                }
            }
            .padding(.top, 6).padding(.trailing, 6) // room for the remove badge
        }
        .scrollIndicators(.never)
    }
}

private struct ImageThumb: View {
    let url: URL
    let remove: () -> Void
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundStyle(Theme.ink.opacity(0.4))
            }
        }
        .frame(width: 64, height: 64)
        .background(Theme.ink.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.ink.opacity(0.12)))
        .overlay(alignment: .topTrailing) {
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill").font(.system(size: 16))
                    .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.65))
            }
            .buttonStyle(.plain).offset(x: 6, y: -6)
            .help("Remove").accessibilityLabel("Remove \(url.lastPathComponent)")
        }
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(url) }
        .help(url.lastPathComponent)
        // Decoded once, not on every keystroke in the composer.
        .task(id: url) { image = NSImage(contentsOf: url) }
    }
}

/// The commands, skills or files matching what is typed, in a panel above the composer as in Monocode.
private struct SuggestionList: View {
    let items: [Suggestion]
    @Binding var selected: Int
    let pick: (Suggestion) -> Void
    /// Where the pointer last was: rows scrolling under a resting pointer must not take the selection from the arrow keys.
    @State private var pointer: CGPoint?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, s in
                        HStack(spacing: 8) {
                            Image(systemName: s.icon).frame(width: 16).foregroundStyle(Theme.ink.opacity(0.6))
                            Text(s.title).font(.system(size: 12, weight: .medium)).lineLimit(1).layoutPriority(1)
                            Text(s.detail).font(.system(size: 11)).foregroundStyle(Theme.ink.opacity(0.5)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).frame(height: 28)
                        .background(i == selected ? Theme.ink.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { pick(s) }
                        .onContinuousHover(coordinateSpace: .global) { phase in
                            guard case .active(let at) = phase, at != pointer else { return }
                            pointer = at
                            selected = i
                        }
                        .id(s.id)
                    }
                }
                .padding(5)
            }
            .scrollIndicators(.never)
            .frame(height: min(CGFloat(items.count) * 29 + 10, 242))
            .onChange(of: selected) { if items.indices.contains(selected) { proxy.scrollTo(items[selected].id) } }
            .onChange(of: items) { if let first = items.first { proxy.scrollTo(first.id, anchor: .top) } }
        }
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.ink.opacity(0.12)))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 4)
    }
}

/// Whether a chat has scrolled off its top: a header above it shows its bottom line only then, as in messengers.
public struct ChatScrolled: PreferenceKey {
    public static let defaultValue = false
    public static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
#endif
