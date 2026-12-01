#if os(macOS)
import AppKit

/// Images pasted or dropped into a composer.
public enum ImagePaste {
    /// The images on the pasteboard as files: image files copied in Finder, or a copied bitmap saved as a PNG.
    public static func imageFiles(from pasteboard: NSPasteboard = .general) -> [URL] {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter { NSImage(contentsOf: $0) != nil }
        if !urls.isEmpty { return urls }
        // Text copied from a rich editor can carry a picture of itself; the text is what was meant.
        guard pasteboard.string(forType: .string) == nil, let image = image(from: pasteboard), let url = try? save(image) else { return [] }
        return [url]
    }

    public static func image(from pasteboard: NSPasteboard) -> NSImage? {
        if let data = pasteboard.data(forType: .png), let image = NSImage(data: data) { return image }
        if let data = pasteboard.data(forType: .tiff), let image = NSImage(data: data) { return image }
        return nil
    }

    public static func save(_ image: NSImage) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-paste-\(UUID().uuidString).png")
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
        return url
    }
}
#endif
