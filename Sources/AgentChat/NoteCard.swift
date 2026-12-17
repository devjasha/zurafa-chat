import SwiftUI

/// A note another Zur or a crew agent sent, which Zurafa typed in as a user message: a card in the sender's
/// colour, so it reads as neither the user's words nor the agent's. Two lines of it until a click opens it; a
/// "finished its turn" note is one line. `size` is the chat's text size (12 on the Mac, 15 on the iPhone).
public struct NoteCard<Face: View>: View {
    public init(note: UserNote, color: String?, to: String, at: Date?, size: CGFloat, @ViewBuilder face: () -> Face) {
        (self.note, self.to, self.at, self.size, self.face) = (note, to, at, size, face())
        rgb = PixelAvatar.rgb(color)
    }
    let note: UserNote
    let rgb: Int
    let to: String
    let at: Date?
    let size: CGFloat
    let face: Face
    @State private var open = false
    @ScaledMetric private var scale: CGFloat = 1
    @Environment(\.colorScheme) private var scheme

    public var body: some View {
        let tint = PixelAvatar.shade("m", rgb: rgb)!
        // The name and labels in a shade that reads on the tint: darker in light mode, lighter in dark.
        let ink = PixelAvatar.shade(scheme == .dark ? "l" : "d", rgb: rgb)!
        let s = size * scale, face = s * 2, pad = face + 7
        let finished = note.text.hasPrefix("finished its turn")
        let time = at.map { $0.formatted(date: .omitted, time: .shortened) }
        let name = noteSender(note.from).name
        // shortcut: guesses the clamp from the length (about 2 lines on a Mac chat, or an iPhone); measure it if it misleads.
        let long = note.text.count > (size >= 15 ? 70 : 120) || note.text.contains("\n")
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    self.face.frame(width: face, height: face)
                        .overlay(Circle().strokeBorder(tint, lineWidth: 1.5).padding(-1))
                    Text(name).font(.system(size: s * 1.04, weight: .semibold)).foregroundStyle(ink).lineLimit(1).layoutPriority(1)
                    if finished && !open {
                        Text(["finished its turn", time].compactMap { $0 }.joined(separator: " · ")).lineLimit(1)
                        Spacer(minLength: 4)
                        Text("Show").fontWeight(.semibold).foregroundStyle(ink)
                    } else {
                        Text("NOTE").font(.system(size: s * 0.8, weight: .semibold)).kerning(0.4).foregroundStyle(ink)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        Text((["→ \(to)"] + [time].compactMap { $0 }).joined(separator: " · ")).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                .font(.system(size: s * 0.96)).foregroundStyle(noteSoft)
                if !finished || open {
                    Text(note.text).font(.system(size: s)).foregroundStyle(noteInk)
                        .lineLimit(open ? nil : 2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, pad)
                    if long && !open {
                        Text("Show all").font(.system(size: s * 0.92, weight: .semibold)).foregroundStyle(ink).padding(.leading, pad)
                    }
                }
            }
            .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(scheme == .dark ? 0.14 : 0.09))
            .overlay(alignment: .leading) { tint.frame(width: 3) }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.22), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 22)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Note from \(name): \(note.text)")
        .accessibilityHint(open ? "Shows less" : "Shows the whole note")
    }
}

#if os(macOS)
private var noteInk: Color { Theme.ink }
private var noteSoft: Color { Theme.inkSoft }
#else
private var noteInk: Color { .primary }
private var noteSoft: Color { .secondary }
#endif

/// A note's sender with no Zur behind it (a crew pane): a dot in the card's colour.
public struct NoteDot: View {
    public init(color: String?) { rgb = PixelAvatar.rgb(color) }
    let rgb: Int
    public var body: some View { Circle().fill(PixelAvatar.shade("m", rgb: rgb)!).frame(width: 8, height: 8).frame(maxWidth: .infinity, maxHeight: .infinity) }
}
