import SwiftUI

// Notes another Zur or a crew agent sent, which Zurafa typed in as user messages, read like a group chat: how a turn
// went is one quiet line (`NoteEvent`), a note with words an incoming bubble with the sender's face (`NoteBubble`),
// the pixel avatar standing free.
// Colour only where it matters: an approval's verb in orange, an error's in red. `size` is the chat's text size
// (12 on the Mac, 15 on the iPhone).

/// "🐧 Reshiram finished its turn          8:39 ›": a click opens what it said. An approval gets Review, which opens
/// the pane (and its approval card there); nothing is answered from this line.
public struct NoteEvent: View {
    public init(name: String, status: NoteStatus, pixel: (avatar: String, color: String)?, at: Date?, size: CGFloat, review: (() -> Void)? = nil) {
        (self.name, self.status, self.pixel, self.at, self.size, self.review) = (name, status, pixel, at, size, review)
    }
    let name: String
    let status: NoteStatus
    let pixel: (avatar: String, color: String)?
    let at: Date?
    let size: CGFloat
    let review: (() -> Void)?
    @State private var open = false
    @ScaledMetric private var scale: CGFloat = 1

    public var body: some View {
        let s = size * scale, face = 18 * scale
        let opens = !status.detail.isEmpty
        let verb: Color = switch status.kind { case .blocked: .orange; case .error: .red; default: noteSoft }
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Button { if opens { withAnimation(.snappy) { open.toggle() } } } label: {
                    HStack(spacing: 7) {
                        NoteFace(name: name, pixel: pixel).frame(width: face, height: face)
                        Text(name).fontWeight(.semibold).foregroundStyle(noteInk).layoutPriority(1)
                        Text(status.verb).foregroundStyle(verb)
                        Spacer(minLength: 4)
                        if let at { Text(at, format: .dateTime.hour().minute()).font(.system(size: s * 0.86)) }
                        if opens {
                            Image(systemName: "chevron.right").font(.system(size: s * 0.7, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if status.kind == .blocked, let review {
                    Button("Review", action: review)
                        .buttonStyle(.plain)
                        .font(.system(size: s * 0.9, weight: .semibold)).foregroundStyle(.black.opacity(0.85))
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(Color.orange, in: Capsule())
                }
            }
            .font(.system(size: s * 0.96)).foregroundStyle(noteSoft).lineLimit(1)
            if open {
                Text(status.detail).font(.system(size: s * 0.96)).foregroundStyle(noteSoft)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .padding(.leading, face + 7)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name) \(status.verb)" + (status.detail.isEmpty ? "" : ": \(status.detail)"))
    }
}

/// A note with words: an incoming bubble in the chat's own bubble colour, the sender's face at its bottom left and its
/// name above in its colour. Three lines until More opens it.
public struct NoteBubble: View {
    public init(name: String, text: String, pixel: (avatar: String, color: String)?, size: CGFloat) {
        (self.name, self.text, self.pixel, self.size) = (name, text, pixel, size)
    }
    let name: String
    let text: String
    let pixel: (avatar: String, color: String)?
    let size: CGFloat
    @State private var open = false
    /// The text is longer than three lines: More shows, and a click opens it.
    @State private var long = false
    @State private var full: CGFloat = 0
    @State private var shown: CGFloat = 0
    @ScaledMetric private var scale: CGFloat = 1
    @Environment(\.colorScheme) private var scheme

    public var body: some View {
        let s = size * scale, face = 26 * scale
        // The name in a shade of its colour that reads on the background: lighter in dark mode, darker in light.
        let tint = pixel.map { PixelAvatar.shade(scheme == .dark ? "l" : "d", rgb: PixelAvatar.rgb($0.color))! } ?? noteSoft
        HStack(alignment: .bottom, spacing: 8) {
            NoteFace(name: name, pixel: pixel).frame(width: face, height: face)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: s * 0.85, weight: .semibold)).foregroundStyle(tint).lineLimit(1).padding(.leading, 12)
                Button { if long { withAnimation(.snappy) { open.toggle() } } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text).font(.system(size: s)).foregroundStyle(noteInk)
                            .lineLimit(open ? nil : 3).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            // Measured: the whole text, laid out hidden at the same width, against the three lines shown.
                            .background(alignment: .topLeading) {
                                Text(text).font(.system(size: s)).fixedSize(horizontal: false, vertical: true).hidden()
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full = $0 }
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shown = $0 }
                            .onChange(of: full + shown) { if !open { long = full > shown + 1 } }
                        if long && !open { Text("More").font(.system(size: s * 0.86)).foregroundStyle(noteSoft) }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(noteBubble, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 6, bottomTrailingRadius: 18, topTrailingRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 40)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Note from \(name): \(text)")
        .accessibilityHint(long ? (open ? "Shows less" : "Shows the whole note") : "")
    }
}

/// A note inside the lead's work fold (variant C: the report is a step of the round it started). A status note is its
/// `NoteEvent` line; words are "🐧 reshiram: WORDS", two lines until a click opens them; a repeat (`ChatTurn.repeats`)
/// is "✓ 🐧 reshiram finished its turn · same report".
public struct NoteStep: View {
    public init(note: UserNote, repeats: Bool, pixel: (avatar: String, color: String)?, size: CGFloat, review: ((String) -> Void)? = nil) {
        (self.note, self.repeats, self.pixel, self.size, self.review) = (note, repeats, pixel, size, review)
    }
    let note: UserNote
    let repeats: Bool
    let pixel: (avatar: String, color: String)?
    let size: CGFloat
    let review: ((String) -> Void)?
    @State private var open = false
    @ScaledMetric private var scale: CGFloat = 1

    public var body: some View {
        let s = size * scale, face = 16 * scale, name = noteSender(note.from).name, status = noteStatus(note.text)
        if let status, !repeats {
            NoteEvent(name: name, status: status, pixel: pixel, at: nil, size: size, review: status.pane.flatMap { pane in review.map { r in { r(pane) } } })
        } else {
            let words = repeats ? " \(status?.verb ?? "said it again") · same report" : ": \(note.text)"
            Button { if !repeats { withAnimation(.snappy) { open.toggle() } } } label: {
                HStack(alignment: .top, spacing: 6) {
                    if repeats {
                        Image(systemName: "checkmark").font(.system(size: s * 0.75, weight: .bold)).foregroundStyle(noteSoft).frame(height: face)
                    }
                    NoteFace(name: name, pixel: pixel).frame(width: face, height: face)
                    Text("\(Text(name).fontWeight(.semibold).foregroundStyle(noteInk))\(words)")
                        .font(.system(size: s * 0.96)).foregroundStyle(noteSoft)
                        .lineLimit(open ? nil : repeats ? 1 : 2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(repeats ? "\(name) \(status?.verb ?? "said it again"), the same report" : "Report from \(name): \(note.text)")
        }
    }
}

/// The sender's pixel avatar, freestanding; a sender with no Zur behind it (a crew pane) gets its initial.
public struct NoteFace: View {
    public init(name: String, pixel: (avatar: String, color: String)?) { (self.name, self.pixel) = (name, pixel) }
    let name: String
    let pixel: (avatar: String, color: String)?
    public var body: some View {
        if let pixel {
            PixelAvatarView(avatar: pixel.avatar, color: pixel.color)
        } else {
            GeometryReader { g in
                Text(name.prefix(1).uppercased()).font(.system(size: g.size.width * 0.7, weight: .semibold)).foregroundStyle(noteSoft)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityHidden(true)
        }
    }
}

#if os(macOS)
private var noteInk: Color { Theme.ink }
private var noteSoft: Color { Theme.inkSoft }
/// The same fill as the user's bubble (ChatView's UserBubble).
private var noteBubble: Color { Theme.ink.opacity(0.1) }
#else
private var noteInk: Color { .primary }
private var noteSoft: Color { .secondary }
private var noteBubble: Color { Color.primary.opacity(0.1) }
#endif
