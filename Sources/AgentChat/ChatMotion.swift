import SwiftUI

// The chat's small motions, in Zurafa's iridescent star colors. Each holds still with Reduce Motion.

public enum Iris {
    public static let pink = Color(red: 1.0, green: 0.62, blue: 0.84)
    public static let lavender = Color(red: 0.74, green: 0.64, blue: 1.0)
    public static let sky = Color(red: 0.55, green: 0.80, blue: 1.0)
    public static let peach = Color(red: 1.0, green: 0.80, blue: 0.62)
    public static let colors = [pink, lavender, sky, peach]
    /// UserDefaults key of the chosen animation color as 0xRRGGBB; -1 keeps the star's colors. Read with @AppStorage so turns that skip redraws still follow it.
    public static let key = "animationColor"
    public static func colors(_ tint: Int) -> [Color] {
        guard tint >= 0 else { return colors }
        return [Color(red: Double(tint >> 16 & 0xFF) / 255, green: Double(tint >> 8 & 0xFF) / 255, blue: Double(tint & 0xFF) / 255)]
    }
}

#if os(macOS)
private let starImage = Bundle.module.image(forResource: "zurafa-star").map { Image(nsImage: $0) }
#else
private let starImage = UIImage(named: "zurafa-star", in: .module, with: nil).map { Image(uiImage: $0) }
#endif

/// Zurafa's star as the mark of a turn in progress: it turns and breathes while the agent works,
/// and gives a little wiggle every so often while it waits on you.
public struct WorkingStar: View {
    public init(waiting: Bool, size: CGFloat = 14) { (self.waiting, self.size) = (waiting, size) }

    public let waiting: Bool
    public var size: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var still

    private struct Pose {
        var angle = 0.0
        var scale = 1.0
    }

    public var body: some View {
        let star = Group {
            if let starImage { starImage.resizable().scaledToFit() }
            else { Image(systemName: "sparkle").foregroundStyle(Iris.lavender) }
        }
        .frame(width: size, height: size)
        if still {
            star
        } else if waiting {
            star.keyframeAnimator(initialValue: Pose(), repeating: true) { view, pose in
                view.rotationEffect(.degrees(pose.angle)).scaleEffect(pose.scale)
            } keyframes: { _ in
                KeyframeTrack(\.angle) {
                    CubicKeyframe(-16, duration: 0.12)
                    CubicKeyframe(14, duration: 0.16)
                    CubicKeyframe(-8, duration: 0.14)
                    CubicKeyframe(0, duration: 0.14)
                    LinearKeyframe(0, duration: 1.6)
                }
                KeyframeTrack(\.scale) {
                    SpringKeyframe(1.18, duration: 0.2)
                    SpringKeyframe(1, duration: 0.36)
                    LinearKeyframe(1, duration: 1.6)
                }
            }
        } else {
            star.keyframeAnimator(initialValue: Pose(), repeating: true) { view, pose in
                view.rotationEffect(.degrees(pose.angle)).scaleEffect(pose.scale)
            } keyframes: { _ in
                KeyframeTrack(\.angle) { LinearKeyframe(360, duration: 2.8) }
                KeyframeTrack(\.scale) {
                    CubicKeyframe(1.14, duration: 1.4)
                    CubicKeyframe(1, duration: 1.4)
                }
            }
        }
    }
}

/// A band of the star's colors sweeping across text, for what the agent is doing right now.
public struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage(Iris.key) private var tint = -1
    @State private var phase: CGFloat = 0

    public func body(content: Content) -> some View {
        if still { content } else {
            content
                .overlay {
                    GeometryReader { g in
                        let band = max(g.size.width * 0.45, 40)
                        LinearGradient(colors: [.clear] + Iris.colors(tint) + [.clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: -band + phase * (g.size.width + band))
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.9).delay(0.3).repeatForever(autoreverses: false)) { phase = 1 }
                }
        }
    }
}

extension View {
    public func shimmer() -> some View { modifier(Shimmer()) }
}

/// A few tiny stars popping out of a point and fading: a turn just finished. Fires on each new `trigger`.
public struct SparkleBurst: View {
    public init(trigger: Int) { self.trigger = trigger }

    public let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage(Iris.key) private var tint = -1
    @State private var out = false
    @State private var shown = false

    public var body: some View {
        let colors = Iris.colors(tint)
        ZStack {
            if shown {
                ForEach(0..<6, id: \.self) { i in
                    let angle = Double(i) / 6 * 2 * .pi - .pi / 2
                    Image(systemName: "sparkle")
                        .font(.system(size: i.isMultiple(of: 2) ? 7 : 5, weight: .bold))
                        .foregroundStyle(colors[i % colors.count])
                        .offset(x: out ? cos(angle) * 15 : 0, y: out ? sin(angle) * 15 : 0)
                        .scaleEffect(out ? 0.4 : 1.1)
                        .opacity(out ? 0 : 1)
                }
            }
        }
        .allowsHitTesting(false)
        .onChange(of: trigger) {
            guard !still else { return }
            out = false
            shown = true
            withAnimation(.easeOut(duration: 0.7)) { out = true } completion: { shown = false }
        }
    }
}

/// Three dots hopping in turn in the star's colors: a tool call still running.
public struct HopDots: View {
    public init() {}

    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage(Iris.key) private var tint = -1

    public var body: some View {
        let colors = Iris.colors(tint)
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(colors[i % colors.count]).frame(width: 4.5, height: 4.5)
                    .phaseAnimator(still ? [0.0] : [0.0, -3.5, 0.0]) { dot, y in dot.offset(y: y) } animation: { y in
                        y == 0 ? .easeIn(duration: 0.22).delay(Double(i) * 0.12) : .easeOut(duration: 0.22)
                    }
            }
        }
        .frame(height: 12)
        .accessibilityLabel("Running")
    }
}

/// The chat's timing, one rhythm on the Mac, the iPhone and the web (chat.js `motion`, chat.css `--ease`): one thing moves at a time.
public enum ChatMotion {
    /// An ease-out that starts quick and settles softly: cubic-bezier(.2, .8, .2, 1).
    public static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
    public static func ease(_ duration: Double) -> Animation { .timingCurve(0.2, 0.8, 0.2, 1, duration: duration) }
    /// The typing bubble growing into the answer.
    public static let morph = 0.3
    /// The work folds once the answer is in, not while it grows.
    public static let fold = 0.2
    /// Each block of an answer fades in, 50 ms after the one before; the last starts at most 0.27 s in.
    public static let block = 0.18, stagger = 0.05, lastStart = 0.27
    /// A step while the agent works, and the typing bubble: a fade, no rise.
    public static let step = 0.15
    /// The user's message rising into place.
    public static let user = 0.2
}

/// What just came in fades in where it lies (rising `rise` pt), timed from `since`, so a row rebuilt meanwhile carries on
/// where it was. Shows at once with Reduce Motion, and for history (nil).
public struct Reveal: ViewModifier {
    let since: Date?
    let delay, duration, rise: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var done = false

    public func body(content: Content) -> some View {
        let end = delay + duration
        if let since, !still, !done, Date().timeIntervalSince(since) < end {
            TimelineView(.animation) { ctx in
                let e = ChatMotion.curve.value(at: min(max((ctx.date.timeIntervalSince(since) - delay) / duration, 0), 1))
                content.opacity(e).offset(y: rise * (1 - e))
            }
            .task {
                try? await Task.sleep(for: .seconds(end - Date().timeIntervalSince(since)))
                done = true
            }
        } else {
            content
        }
    }
}

extension View {
    /// Block `index` of an answer that came in at `since` (see `Reveal`): blocks appear one after another.
    public func reveal(_ since: Date?, block index: Int) -> some View {
        modifier(Reveal(since: since, delay: min(Double(index) * ChatMotion.stagger, ChatMotion.lastStart), duration: ChatMotion.block, rise: 4))
    }
    /// A step that came in at `since` while the agent works: a fade only.
    public func fadeIn(_ since: Date?) -> some View { modifier(Reveal(since: since, delay: 0, duration: ChatMotion.step, rise: 0)) }
}

/// Shows its content at `shown` (0...1) of its height, laid out again each frame of an animation, so what holds the
/// chat follows the fold: the iPhone's bottom anchor, the Mac's table row. Clip it.
public struct Collapse: Layout {
    public var shown: Double
    public init(shown: Double) { self.shown = shown }
    public var animatableData: Double {
        get { shown }
        set { shown = newValue }
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: size.width, height: size.height * shown)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

/// When a turn's work shows, given when it stopped being live (`answered`): the work stays out while the answer grows
/// in (`ChatMotion.morph`), folds after it (`ChatMotion.fold`), then leaves the view. Nothing waits with Reduce Motion.
public enum FoldAfter {
    public enum Phase: Equatable { case none, held, folding }
    public static func phase(_ answered: Date?, still: Bool, now: Date = Date()) -> Phase {
        guard let answered, !still else { return .none }
        let t = now.timeIntervalSince(answered)
        return t < ChatMotion.morph ? .held : t < ChatMotion.morph + ChatMotion.fold ? .folding : .none
    }
    /// Redraws (`tick`) when the hold ends, in the fold's animation, and when the fold ends.
    @MainActor public static func run(_ answered: Date?, still: Bool, tick: @escaping () -> Void) async {
        guard let answered, phase(answered, still: still) != .none else { return }
        func wait(_ until: Double) async -> Bool {
            let left = until - Date().timeIntervalSince(answered)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            return !Task.isCancelled
        }
        guard await wait(ChatMotion.morph) else { return }
        withAnimation(ChatMotion.ease(ChatMotion.fold)) { tick() }
        guard await wait(ChatMotion.morph + ChatMotion.fold) else { return }
        tick()
    }
}

extension AnyTransition {
    /// The user's message: rises a little into place as it fades in.
    public static let rise = AnyTransition.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity)
}
