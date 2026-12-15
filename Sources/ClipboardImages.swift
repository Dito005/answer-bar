import AppKit

enum ClipboardImages {
    static var containsImage: Bool {
        jpeg() != nil
    }

    static func jpeg() -> Data? {
        let pasteboard = NSPasteboard.general
        if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            return jpegData(from: NSImage(data: data))
        }
        if let file = pasteboard.data(forType: NSPasteboard.PasteboardType("public.file-url")),
           let raw = String(data: file, encoding: .utf8),
           let url = URL(string: raw),
           let image = NSImage(contentsOf: url) {
            return jpegData(from: image)
        }
        if let images = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let image = images.first {
            return jpegData(from: image)
        }
        return nil
    }

    static func jpegData(from image: NSImage?) -> Data? {
        guard let image, image.size.width > 1, image.size.height > 1 else { return nil }
        let maxWidth: CGFloat = 1400
        let scale = min(1, maxWidth / image.size.width)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let rendered = NSImage(size: size)
        rendered.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        rendered.unlockFocus()
        guard let tiff = rendered.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.62])
    }
}
