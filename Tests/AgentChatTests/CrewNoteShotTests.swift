#if os(macOS)
@testable import AgentChat
import SwiftUI
import XCTest

/// Off-screen shots of crew notes in the lead's fold (variant C), folded and open, with fake data, when ZURAFA_SHOTS
/// names a folder.
final class CrewNoteShotTests: XCTestCase {
    static let lines = [
        #"{"kind":"user","id":"c0","text":"How far is the dictation?","at":"2026-12-23T13:58:00Z"}"#,
        #"{"kind":"assistant","id":"c0a","text":"Live Activity C3 is in review; the dictation starts next.","at":"2026-12-23T13:58:20Z"}"#,
        #"{"kind":"user","id":"c1","text":"<zurafa from=\"captain reshiram\">Dictation redesign started: t32 on dictation-redesign (B2-1 pixel animation exactly, one button no icons, card when keyboard closed, K1 when open, recognition fixes).</zurafa>","at":"2026-12-23T14:00:00Z"}"#,
        #"{"kind":"tool","id":"c1t","tool":"Read","input":"handoffs/2026-12-23-dictation.md","title":"Read handoffs/2026-12-23-dictation.md","at":"2026-12-23T14:00:01Z"}"#,
        #"{"kind":"result","for":"c1t","text":"ok","ok":true,"at":"2026-12-23T14:00:01Z"}"#,
        #"{"kind":"assistant","id":"c1a","text":"Reshiram started the dictation. It is built in pane t32: the B2-1 pixel animation, one button without icons, the card while the keyboard is closed and K1 while it is open.","at":"2026-12-23T14:00:02Z"}"#,
        #"{"kind":"user","id":"c2","text":"<zurafa from=\"t33 zur: reshiram\">finished its turn: Dictation redesign started: t32 on dictation-redesign (B2-1 pixel animation exactly…; see zurafa read t33</zurafa>","at":"2026-12-23T14:00:30Z"}"#,
        #"{"kind":"assistant","id":"c2a","text":"That is Reshiram's start again; nothing new.","at":"2026-12-23T14:00:32Z"}"#,
        #"{"kind":"user","id":"c3","text":"<zurafa from=\"t7 zur: reshiram\">is blocked (permission); see zurafa read t7</zurafa>","at":"2026-12-23T14:02:00Z"}"#,
        #"{"kind":"assistant","id":"c3a","text":"Reshiram waits on an approval in t7.","at":"2026-12-23T14:02:04Z"}"#,
    ]

    @MainActor func testShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        var log = ChatLog()
        log.add(Self.lines.map { Data($0.utf8) })
        let turns = log.turns(live: false)
        XCTAssertEqual(turns.count, 3, "the repeat joined the report's round")
        let agent = ChatAgent(id: "claude", name: "giratina", dir: nil, state: .idle)
        let faces = [ChatZur(name: "reshiram", avatar: "penguin", color: "orange")]
        for scheme in [ColorScheme.light, .dark] {
            for open in [false, true] {
                let view = VStack(alignment: .leading, spacing: 14) {
                    ForEach(turns) { turn in
                        var v = TurnView(turn: turn, agent: agent, live: false, last: false)
                        let _ = (v.opened = open ? true : nil)
                        v
                    }
                }
                .frame(width: 430).padding(16)
                .background(scheme == .dark ? Color(white: 0.12) : Color(white: 0.98))
                .environment(\.colorScheme, scheme)
                .environment(\.chatFaces, faces)
                .environment(\.chatOpenPane) { _ in }
                let host = NSHostingView(rootView: view)
                host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = host
                host.frame = NSRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                let name = "mac-crew-notes-\(open ? "open" : "folded")-\(scheme == .dark ? "dark" : "light").png"
                try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }
}
#endif
