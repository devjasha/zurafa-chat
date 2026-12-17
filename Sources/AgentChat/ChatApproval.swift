#if os(macOS)
import SwiftUI

/// Presses on the chat's approval card: auto mode takes a second press of the same option within 4 s;
/// every other option answers at once.
struct ChatPress {
    private(set) var armed: (option: Int, until: Date)?

    static func isAutoMode(_ label: String) -> Bool { label.localizedCaseInsensitiveContains("auto mode") }

    /// The option to answer, or nil when the press only armed auto mode (or names no option).
    mutating func press(_ n: Int, labels: [String], now: Date = Date()) -> Int? {
        guard labels.indices.contains(n - 1) else { return nil }
        guard Self.isAutoMode(labels[n - 1]) else { armed = nil; return n }
        if let a = armed, a.option == n, now < a.until { armed = nil; return n }
        armed = (n, now.addingTimeInterval(4))
        return nil
    }

    func isArmed(_ n: Int, now: Date = Date()) -> Bool { armed.map { $0.option == n && now < $0.until } ?? false }
}

/// A key on the chat's approval card: 1–9 pick, Esc says No, ⌘↩ says Yes (only while option 1 is a plain
/// Yes). Only while the card is `armed`, by ⌘⇧Y: the message box never answers, since every message starts
/// in an empty box; and plain Return never approves.
enum ChatApprovalKey: Equatable {
    case option(Int), no

    static func of(characters: String, escape: Bool, isReturn: Bool, command: Bool, otherModifiers: Bool = false,
                   armed: Bool, labels: [String]) -> ChatApprovalKey? {
        guard armed, !labels.isEmpty, !otherModifiers else { return nil }
        if escape { return command ? nil : .no }
        if isReturn { return command && plainYes(labels) ? .option(1) : nil }
        guard !command, characters.count == 1, let n = Int(characters), (1...labels.count).contains(n) else { return nil }
        return .option(n)
    }

    /// Option 1 says Yes, not "always", "don't ask again" or auto mode.
    static func plainYes(_ labels: [String]) -> Bool {
        guard let first = labels.first?.lowercased().replacingOccurrences(of: "’", with: "'") else { return false }
        return first.hasPrefix("yes") && !first.contains("auto mode") && !first.contains("always") && !first.contains("don't ask again")
    }
}

/// A permission prompt above the composer: what it wants, the command, and its options in a 2×2 grid,
/// numbered as in the terminal. Option 1 is prominent, No is red, "always" and auto mode are orange,
/// with any warning the host gives under its option.
struct ChatApprovalCard: View {
    let permission: ChatPermission
    let message: String?
    /// ⌘⇧Y brought the keyboard here: the card shows its focus and its keys.
    var armed = false
    var answer: (String) -> Void
    var showTerminal: () -> Void
    @Binding var press: ChatPress

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                Text(permission.title ?? "Needs your permission").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Button("Open terminal ›", action: showTerminal).buttonStyle(.link).font(.system(size: 12))
            }
            if let message, !message.isEmpty { Text(message).font(.system(size: 12)).foregroundStyle(.secondary) }
            if let detail = permission.detail, !detail.isEmpty {
                let text = Text(detail).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                ViewThatFits(in: .vertical) { text; ScrollView { text } }
                    .frame(maxHeight: 8 * 15 + 16)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            }
            if permission.options.isEmpty {
                Text("Waiting for the prompt's menu…").font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)], alignment: .leading, spacing: 6) {
                    ForEach(Array(permission.options.enumerated()), id: \.offset) { option($0 + 1, $1) }
                }
                Text(armed ? "1–\(permission.options.count) pick · Esc No · ⌘↩ Yes" : "⇧⌘Y for the keyboard: 1–\(permission.options.count) pick · Esc No · ⌘↩ Yes")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12))
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { if armed { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2) } }
        .padding(.bottom, 8)
    }

    private func option(_ n: Int, _ label: String) -> some View {
        let title = press.isArmed(n) ? "Press \(n) again to switch to auto mode" : label
        let lower = label.lowercased()
        let warning = permission.warnings[n]
        let tint: Color? = n == 1 ? nil : lower.hasPrefix("no") ? .red
            : ChatPress.isAutoMode(label) || warning != nil || lower.contains("always") || lower.contains("ask again") ? .orange : nil
        // Stock buttons hold one line: a label too long for it shows in full under its button.
        let button = { (oneLine: Bool) in
            Button { tap(n) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(n)").font(.system(size: 11, weight: .semibold).monospacedDigit()).opacity(0.7)
                    Text(title).fixedSize(horizontal: oneLine, vertical: false)
                        .foregroundStyle(n == 1 ? AnyShapeStyle(.primary) : AnyShapeStyle(tint ?? .primary))
                    Spacer(minLength: 0)
                }
            }
            .modifier(ChatOptionStyle(prominent: n == 1, tint: tint))
            .accessibilityLabel("Option \(n): \(title)")
            .accessibilityHint(warning ?? "")
            .help(title)
        }
        return VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                button(true)
                VStack(alignment: .leading, spacing: 3) {
                    button(false)
                    Text(title).font(.system(size: 11)).foregroundStyle(tint ?? .secondary).fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
            }
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            }
        }
    }

    /// A press, from a click or a key.
    func tap(_ n: Int) {
        if let pick = press.press(n, labels: permission.options) { answer(String(pick)) }
    }
}

private struct ChatOptionStyle: ViewModifier {
    let prominent: Bool
    let tint: Color?
    func body(content: Content) -> some View {
        if prominent { content.buttonStyle(.borderedProminent).controlSize(.large) }
        else { content.buttonStyle(.bordered).controlSize(.large).tint(tint) }
    }
}
#endif
