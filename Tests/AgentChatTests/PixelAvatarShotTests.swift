#if os(macOS)
@testable import AgentChat
import SwiftUI
import XCTest

/// Off-screen shots of every pixel avatar at 16, 18, 28 and 34 pt, light and dark, when ZURAFA_SHOTS names a folder.
final class PixelAvatarShotTests: XCTestCase {
    @MainActor func testShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        for scheme in [ColorScheme.light, .dark] {
            let view = Grid(alignment: .center, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("")
                    ForEach(PixelAvatar.all) { Text($0.title).font(.system(size: 9)).fixedSize() }
                }
                ForEach([16, 18, 28, 34], id: \.self) { size in
                    GridRow {
                        Text("\(size) pt").font(.system(size: 10)).foregroundStyle(.secondary)
                        ForEach(Array(PixelAvatar.all.enumerated()), id: \.offset) { i, art in
                            PixelAvatarView(avatar: art.id, color: PixelAvatar.colors[i % PixelAvatar.colors.count].id)
                                .frame(width: CGFloat(size), height: CGFloat(size))
                        }
                    }
                }
            }
            .padding(14)
            .foregroundStyle(scheme == .dark ? Color.white : .black)
            .background(scheme == .dark ? Color(white: 0.12) : Color(white: 0.98))
            .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("pixel-avatars-\(scheme == .dark ? "dark" : "light").png"))
        }
    }
}
#endif
