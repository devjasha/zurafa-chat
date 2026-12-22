import SwiftUI

/// The user's pixel-art icon for their Hermes: one of a few 12×12 drawings in a color they pick.
/// Shared by the Mac and the phone; the daemon keeps the two ids in hermes.json.
public struct PixelAvatar: Identifiable, Equatable {
    public let id: String
    public let title: String
    /// 12 rows of 12: `.` clear, `o` outline, `d` dark, `m` the color, `l` light, `w` white, `k` black,
    /// `r` blush, `y` gold, `s` skin.
    public let rows: [String]

    public static let all: [PixelAvatar] = [
        PixelAvatar(id: "robot", title: "Robot", rows: [
            ".....ll.....",
            ".....oo.....",
            "..oooooooo..",
            ".ollmmmmmmo.",
            "domwwmmwwmod",
            "domwkmmwkmod",
            "dommmmmmmmod",
            ".ommkkkkmmo.",
            ".olmmmmmmdo.",
            "..oooooooo..",
            "...odmmdo...",
            "..oooooooo..",
        ]),
        PixelAvatar(id: "cat", title: "Cat", rows: [
            ".o........o.",
            ".oo......oo.",
            ".olo....omo.",
            ".olmoooommo.",
            ".ommmmmmmmo.",
            "omkwmmmmkwmo",
            "omkkmmmmkkmo",
            "ormmmrrmmmro",
            ".ommkmmkmmo.",
            ".olmmkkmmdo.",
            "..oommmmoo..",
            "....oooo....",
        ]),
        PixelAvatar(id: "penguin", title: "Penguin", rows: [
            "....oooo....",
            "..oommmmoo..",
            ".ommmmmmmmo.",
            ".omwwmmwwmo.",
            "omwkwwwwkwmo",
            "omwwwyywwwmo",
            "omwwwyywwwmo",
            "omwwwwwwwwmo",
            "omwwwwwwwwmo",
            ".omwwwwwwmo.",
            "..oooooooo..",
            "..yy....yy..",
        ]),
        PixelAvatar(id: "ghost", title: "Ghost", rows: [
            "....oooo....",
            "..oollmmoo..",
            ".ollmmmmmmo.",
            ".olmmmmmmmo.",
            "omwkmmmmwkmo",
            "omkkmmmmkkmo",
            "ommmmmmmmmmo",
            "ommmmkkmmmmo",
            "ommmmmmmmmmo",
            "ommmmmmmmmdo",
            "omo.ommo.omo",
            ".o...oo...o.",
        ]),
        PixelAvatar(id: "owl", title: "Owl", rows: [
            ".o........o.",
            ".oo......oo.",
            ".ommmmmmmmo.",
            "ommmmmmmmmmo",
            "omwwwmmwwwmo",
            "owwkwmmwkwwo",
            "omwwwyywwwmo",
            "ommmmyymmmmo",
            "omlmlmmlmlmo",
            "omllllllllmo",
            ".ommllllmmo.",
            "..oyyooyyo..",
        ]),
        PixelAvatar(id: "frog", title: "Frog", rows: [
            "............",
            ".ooo....ooo.",
            "owkwo..owkwo",
            "owwwoooowwwo",
            "ommmmmmmmmmo",
            "ollmmmmmmmmo",
            "orkmmmmmmkro",
            "ommkkkkkkmmo",
            ".ommmmmmmmo.",
            ".ollllllllo.",
            "oommoooommoo",
            "oddo....oddo",
        ]),
        PixelAvatar(id: "alien", title: "Alien", rows: [
            ".l........l.",
            "..o......o..",
            "...oooooo...",
            "..ommmmmmo..",
            ".olmmmmmmmo.",
            "ommmmmmmmmmo",
            "okkkmmmmkkko",
            "okwkkmmkkwko",
            ".okkmmmmkko.",
            "..ommmmmmo..",
            "...omkkmo...",
            "....oooo....",
        ]),
        PixelAvatar(id: "slime", title: "Slime", rows: [
            "............",
            ".....oo.....",
            "....olmo....",
            "...olmmmo...",
            "..olmmmmmo..",
            ".olmmmmmmmo.",
            ".omkwmmkwmo.",
            "ommkkmmkkmmo",
            "ormmkmmkmmro",
            "ommmmkkmmmmo",
            "odmmmmmmmmdo",
            ".oooooooooo.",
        ]),
        PixelAvatar(id: "knight", title: "Knight", rows: [
            "......ll....",
            ".....ll.....",
            "...oooooo...",
            "..ollmmmmo..",
            ".olmmmmmmmo.",
            ".ommmmmmmmo.",
            ".okykkkkyko.",
            ".omddmmddmo.",
            ".omkmmmmkmo.",
            ".ommmmmmmmo.",
            "..oddmmddo..",
            "...oooooo...",
        ]),
        PixelAvatar(id: "bear", title: "Bear", rows: [
            "............",
            ".ooo....ooo.",
            "olmoooooomlo",
            "ommmmmmmmmmo",
            "omkwmmmmkwmo",
            "omkkmmmmkkmo",
            "ommmwwwwmmmo",
            "ommwwkkwwmmo",
            "ormwwwwwwmro",
            ".ommwwwwmmo.",
            "..oommmmoo..",
            "....oooo....",
        ]),
        PixelAvatar(id: "bunny", title: "Bunny", rows: [
            "..oo....oo..",
            ".olo....olo.",
            ".oro....oro.",
            ".oro....oro.",
            ".omoooooomo.",
            "ommmmmmmmmmo",
            "omkwmmmmkwmo",
            "omkkmmmmkkmo",
            "ommmmrrmmmmo",
            ".ommmwwmmmo.",
            "..ommmmmmo..",
            "...oooooo...",
        ]),
        PixelAvatar(id: "wyrmling", title: "Wyrmling", rows: [
            "...o....o...",
            "..oyo..oyo..",
            "..oooooooo..",
            "doommmmmmood",
            "domwkmmwkmod",
            "domkkmmkkmod",
            "dommmrrmmmod",
            ".omllllllmo.",
            ".omllllllmo.",
            "..omllllmo..",
            "...ommmmooo.",
            "....oooo.oo.",
        ]),
        PixelAvatar(id: "hatchling", title: "Hatchling", rows: [
            "............",
            "...o....o...",
            "...oooooo...",
            "..ommmmmmo..",
            "o.okwmmkwo.o",
            "owokkmmkkowo",
            "owommmmmmowo",
            "owwowwwwowwo",
            "owmwwwwwwmwo",
            "owwwwmwwwwwo",
            ".owwwwwwmwo.",
            "..oooooooo..",
        ]),
        PixelAvatar(id: "dragon", title: "Dragon", rows: [
            ".oo.........",
            "oyyo........",
            ".oyyoooo....",
            "..oyommmoo..",
            ".oommmmwkmo.",
            "ommmmmmmmmmo",
            "dommmmmmmmko",
            "odmmmmoooooo",
            "dommmmowowo.",
            "odmmmmmmmo..",
            ".odmmmmmo...",
            "..oooooo....",
        ]),
    ]

    /// The colors to pick from, as 0xRRGGBB.
    public static let colors: [(id: String, title: String, rgb: Int)] = [
        ("red", "Red", 0xE5484D), ("orange", "Orange", 0xF2853A), ("yellow", "Yellow", 0xF5C542), ("green", "Green", 0x46A758),
        ("teal", "Teal", 0x12A594), ("blue", "Blue", 0x3E7BFA), ("purple", "Purple", 0x8E4EC6), ("pink", "Pink", 0xE93D82),
    ]

    /// The first 10, in this order, are the ones a name picks from (`Captain.pixel`): frozen, so adding drawings moves nobody.
    public static let byName = all.prefix(10)
    /// Retired ids, as saved looks still hold them, and the drawings that took their place.
    public static let renamed = ["fox": "penguin", "wizard": "bear"]

    /// An unknown or empty id (nothing picked yet, or a newer client's) is the first one.
    public static func of(_ id: String?) -> PixelAvatar {
        let id = id.map { renamed[$0] ?? $0 }
        return all.first { $0.id == id } ?? all[0]
    }
    public static func rgb(_ id: String?) -> Int { (colors.first { $0.id == id } ?? colors[5]).rgb }

    /// A pixel's color: shades of `rgb` for o/d/m/l, fixed ones for the rest; nil is clear.
    public static func shade(_ c: Character, rgb: Int) -> Color? {
        func mix(_ to: Double, _ t: Double) -> Color {
            let parts = [16, 8, 0].map { Double((rgb >> $0) & 0xFF) / 255 }.map { $0 + (to - $0) * t }
            return Color(red: parts[0], green: parts[1], blue: parts[2])
        }
        switch c {
        case "o": return mix(0, 0.65)
        case "d": return mix(0, 0.3)
        case "m": return mix(0, 0)
        case "l": return mix(1, 0.45)
        case "w": return Color(white: 0.96)
        case "k": return Color(red: 0.12, green: 0.12, blue: 0.16)
        case "r": return Color(red: 1, green: 0.56, blue: 0.64)
        case "y": return Color(red: 1, green: 0.83, blue: 0.3)
        case "s": return Color(red: 0.96, green: 0.79, blue: 0.63)
        default: return nil
        }
    }
}

/// An avatar drawn crisp at any size: each shade's pixels fill as one unsmoothed path.
public struct PixelAvatarView: View {
    public init(avatar: String?, color: String?) { (self.avatar, self.color) = (avatar, color) }
    public let avatar: String?
    public let color: String?
    public var body: some View {
        let art = PixelAvatar.of(avatar)
        let rgb = PixelAvatar.rgb(color)
        return Canvas { ctx, size in
            let cell = min(size.width, size.height) / 12
            var paths: [Character: Path] = [:]
            for (y, row) in art.rows.enumerated() {
                for (x, c) in row.enumerated() where c != "." {
                    paths[c, default: Path()].addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                }
            }
            for (c, path) in paths {
                if let shade = PixelAvatar.shade(c, rgb: rgb) { ctx.fill(path, with: .color(shade), style: FillStyle(antialiased: false)) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel(art.title)
    }
}

/// The avatar as a tile, as small rows show it (16–26 pt): the sprite in light tints on a squircle of its colour, so every
/// face has the same shape and the colour does the identifying.
public struct PixelAvatarTile: View {
    public init(avatar: String?, color: String?) { (self.avatar, self.color) = (avatar, color) }
    public let avatar: String?
    public let color: String?
    @Environment(\.colorScheme) private var scheme
    public var body: some View {
        let art = PixelAvatar.of(avatar), rgb = PixelAvatar.rgb(color), dark = scheme == .dark
        func mix(_ to: Double, _ t: Double) -> Color {
            let p = [16, 8, 0].map { Double((rgb >> $0) & 0xFF) / 255 }.map { $0 + (to - $0) * t }
            return Color(red: p[0], green: p[1], blue: p[2])
        }
        // On the tile the sprite is drawn light: the outline in the colour's dark, the body almost white.
        let light: [Character: Color] = ["o": mix(0, 0.55), "d": mix(1, 0.6), "m": mix(1, 0.92), "l": mix(1, 0.75)]
        return Canvas { ctx, size in
            let side = min(size.width, size.height), inset = side * 0.14, cell = (side - 2 * inset) / 12
            let tile = Path(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: side * 0.28, style: .continuous)
            ctx.fill(tile, with: .linearGradient(Gradient(colors: [mix(1, dark ? 0.15 : 0.55), mix(dark ? 0 : 1, 0.25)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: side)))
            ctx.stroke(tile, with: .color(.white.opacity(dark ? 0.18 : 0.5)), lineWidth: 0.75)
            var paths: [Character: Path] = [:]
            for (y, row) in art.rows.enumerated() {
                for (x, c) in row.enumerated() where c != "." {
                    paths[c, default: Path()].addRect(CGRect(x: inset + CGFloat(x) * cell, y: inset + CGFloat(y) * cell, width: cell, height: cell))
                }
            }
            for (c, path) in paths {
                if let shade = light[c] ?? PixelAvatar.shade(c, rgb: rgb) { ctx.fill(path, with: .color(shade), style: FillStyle(antialiased: false)) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel(art.title)
    }
}

/// The avatar as a busy light: it bobs gently while the agent works, and sits still when idle.
public struct WorkingAvatar: View {
    public init(avatar: String?, color: String?, working: Bool) { (self.avatar, self.color, self.working) = (avatar, color, working) }
    public let avatar: String?
    public let color: String?
    public let working: Bool
    public var body: some View {
        if working {
            PhaseAnimator([0.0, -2.0]) { y in
                PixelAvatarView(avatar: avatar, color: color).offset(y: y)
            } animation: { _ in .easeInOut(duration: 0.5) }
        } else {
            PixelAvatarView(avatar: avatar, color: color)
        }
    }
}

/// The avatars in a grid and the colors as swatches; picks set the two ids.
public struct PixelAvatarPicker: View {
    public init(avatar: Binding<String>, color: Binding<String>) { (_avatar, _color) = (avatar, color) }
    @Binding var avatar: String
    @Binding var color: String
    public var body: some View {
        let picked = PixelAvatar.of(avatar).id
        let tint = PixelAvatar.colors.first { $0.id == color }?.id ?? PixelAvatar.colors[5].id
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 6), count: 5), alignment: .leading, spacing: 6) {
                ForEach(PixelAvatar.all) { art in
                    Button { avatar = art.id } label: {
                        PixelAvatarView(avatar: art.id, color: color).padding(5).frame(width: 40, height: 40)
                            .background(Color.primary.opacity(art.id == picked ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.accentColor, lineWidth: art.id == picked ? 2 : 0))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(art.title)
                    .accessibilityLabel(art.title)
                    .accessibilityAddTraits(art.id == picked ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                ForEach(PixelAvatar.colors, id: \.id) { swatch in
                    Button { color = swatch.id } label: {
                        Circle().fill(PixelAvatar.shade("m", rgb: swatch.rgb) ?? .clear).frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.5), lineWidth: swatch.id == tint ? 2 : 0).padding(-3))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(swatch.title)
                    .accessibilityLabel(swatch.title)
                    .accessibilityAddTraits(swatch.id == tint ? .isSelected : [])
                }
            }
            .padding(.leading, 3)
        }
    }
}

extension EnvironmentValues {
    /// Set on a Hermes chat: its answers show this avatar (avatar id, color id) in place of the agent's glyph.
    @Entry public var pixelAvatar: (avatar: String, color: String)?
}
