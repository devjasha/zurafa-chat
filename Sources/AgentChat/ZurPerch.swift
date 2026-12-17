import SwiftUI

/// A Zur a chat may tag ("@NAME"), with the pixel avatar that perches on the composer when it is.
public struct ChatZur: Hashable, Identifiable {
    public let name: String
    public let avatar: String
    public let color: String
    /// The machine it runs on, as a note from it names it ("captain NAME@HOST"); nil on this one.
    public var host: String?
    #if os(macOS)
    /// Its picture, which its notes in a chat show with the pixel avatar as a badge.
    public var photo: NSImage?
    #endif
    public var id: String { name }
    /// The Zur a note's sender names: "NAME@HOST" the one on that host, else any of that name, this machine's first.
    public static func sender(_ from: String, in zurs: [ChatZur]) -> ChatZur? {
        let s = noteSender(from)
        return zurs.first { $0.name == s.name && $0.host == s.host } ?? zurs.first { $0.name == s.name }
    }
    public init(name: String, avatar: String, color: String) { (self.name, self.avatar, self.color) = (name, avatar, color) }
}

/// The tagged Zur's pixel avatar on the composer's top edge: it slides in along the edge, hops
/// twice and sits there while the tag is in the text, and hops off when it goes.
public struct ZurPerch: View {
    public init(zur: ChatZur?, size: CGFloat = 22) { (self.zur, self.size) = (zur, size) }
    let zur: ChatZur?
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    public var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let zur {
                Hopper(zur: zur, size: size, still: still).id(zur.name)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .offset(y: -size * 0.5))))
            }
        }
        .frame(height: size, alignment: .bottomLeading)
        .animation(.snappy(duration: 0.2), value: zur?.name)
        .allowsHitTesting(false)
    }
}

private struct Hop {
    var x: CGFloat = -1
    var y: CGFloat = 0
    var squash: CGFloat = 1
    var opacity: Double = 0
}

private struct Hopper: View {
    let zur: ChatZur
    let size: CGFloat
    let still: Bool
    @State private var plays = 0

    var body: some View {
        PixelAvatarView(avatar: zur.avatar, color: zur.color)
            .frame(width: size, height: size)
            .keyframeAnimator(initialValue: still ? Hop(x: 0, opacity: 1) : Hop(), trigger: plays) { view, hop in
                view.scaleEffect(x: 2 - hop.squash, y: hop.squash, anchor: .bottom)
                    .offset(x: hop.x * size * 1.4, y: hop.y * size)
                    .opacity(hop.opacity)
            } keyframes: { _ in
                // Slides in from the left along the edge, then two hops, the second smaller, each landing with a squash.
                KeyframeTrack(\.x) {
                    CubicKeyframe(-1, duration: 0)
                    SpringKeyframe(0, duration: 0.32, spring: .snappy)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0, duration: 0)
                    LinearKeyframe(1, duration: 0.14)
                }
                KeyframeTrack(\.y) {
                    LinearKeyframe(0, duration: 0.32)
                    CubicKeyframe(-0.45, duration: 0.15)
                    CubicKeyframe(0, duration: 0.13)
                    CubicKeyframe(-0.2, duration: 0.1)
                    CubicKeyframe(0, duration: 0.09)
                }
                KeyframeTrack(\.squash) {
                    LinearKeyframe(1, duration: 0.3)
                    CubicKeyframe(0.86, duration: 0.05)
                    CubicKeyframe(1.08, duration: 0.1)
                    CubicKeyframe(1, duration: 0.12)
                    CubicKeyframe(0.9, duration: 0.04)
                    SpringKeyframe(1, duration: 0.15)
                }
            }
            .onAppear { if !still { plays += 1 } }
            .accessibilityLabel("Zur \(zur.name)")
    }
}
