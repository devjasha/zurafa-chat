import SwiftUI

/// The screenshots a user message sent, at the top of its bubble: one wide, several in two columns. `load` gives a
/// thumbnail (nil: the file is gone, a quiet placeholder shows); a click on one calls `open` with its path.
/// `width` is the bubble's image width (200 pt on the Mac, 220 on the iPhone).
public struct SentShots: View {
    public init(paths: [String], width: CGFloat, load: @escaping (String) async -> CGImage?, open: @escaping (String) -> Void) {
        (self.paths, self.width, self.load, self.open) = (paths, width, load, open)
    }
    let paths: [String]
    let width: CGFloat
    let load: (String) async -> CGImage?
    let open: (String) -> Void

    public var body: some View {
        if paths.count == 1 {
            Shot(path: paths[0], size: CGSize(width: width, height: (width * 0.68).rounded()), load: load, open: open)
        } else {
            let side = ((width - 3) / 2).rounded(.down)
            LazyVGrid(columns: [GridItem(.fixed(side), spacing: 3), GridItem(.fixed(side), spacing: 3)], alignment: .leading, spacing: 3) {
                ForEach(paths, id: \.self) { Shot(path: $0, size: CGSize(width: side, height: side), load: load, open: open) }
            }
            .frame(width: width, alignment: .leading)
        }
    }

    private struct Shot: View {
        let path: String
        let size: CGSize
        let load: (String) async -> CGImage?
        let open: (String) -> Void
        @State private var image: CGImage?
        @State private var gone = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            Group {
                if let image {
                    Button { open(path) } label: {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                            .frame(width: size.width, height: size.height).clipShape(shape).contentShape(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Screenshot")
                    .accessibilityHint("Opens it")
                } else if gone {
                    Label("Screenshot no longer on the Mac", systemImage: "photo")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .frame(width: size.width, alignment: .leading)
                        .background(Color.gray.opacity(0.15), in: shape)
                } else {
                    shape.fill(Color.gray.opacity(0.15)).frame(width: size.width, height: size.height)
                }
            }
            .task(id: path) {
                image = await load(path)
                gone = image == nil
            }
        }
    }
}
