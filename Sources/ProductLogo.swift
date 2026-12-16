import AppKit

/// Flat product marks from Remix Icon, used on the usage cards.
enum ProductLogo {
    private static var cache: [String: NSImage] = [:]

    static func image(for id: String, size: CGFloat) -> NSImage {
        let key = "\(id)-\(Int(size * 10))"
        if let cached = cache[key] { return cached }
        let image = load(id)
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        cache[key] = image
        return image
    }

    private static func load(_ id: String) -> NSImage {
        let file: String
        switch id {
        case "codex": file = "openai-line"
        case "gemini": file = "gemini-line"
        case "cursor": file = "cursor-ai-fill"
        default: file = "grok-ai-line"
        }
        let bundled = Bundle.main.url(forResource: file, withExtension: "svg", subdirectory: "Icons")
        let dev = URL(fileURLWithPath: #file)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/Icons/\(file).svg")
        if let url = bundled ?? (FileManager.default.fileExists(atPath: dev.path) ? dev : nil),
           let image = NSImage(contentsOf: url),
           let copy = image.copy() as? NSImage {
            return copy
        }
        return NSImage(size: NSSize(width: 24, height: 24))
    }
}
