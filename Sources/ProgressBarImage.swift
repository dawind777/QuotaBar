import AppKit

enum ProgressBarImage {
    /// Compact menu-bar gauge: track + fill + tiny percent.
    static func make(percent: Double?, width: CGFloat = 52, height: CGFloat = 14) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        defer { image.unlockFocus() }

        let bounds = NSRect(x: 0, y: 0, width: width, height: height)
        NSColor.clear.setFill()
        bounds.fill()

        let barHeight: CGFloat = 6
        let barY = (height - barHeight) / 2
        let barRect = NSRect(x: 1, y: barY, width: width - 2, height: barHeight)

        let track = NSBezierPath(roundedRect: barRect, xRadius: 3, yRadius: 3)
        NSColor.labelColor.withAlphaComponent(0.22).setFill()
        track.fill()

        guard let percent else {
            image.isTemplate = false
            return image
        }

        let clamped = min(100, max(0, percent))
        let fillWidth = max(barHeight, barRect.width * CGFloat(clamped / 100))
        let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: fillWidth, height: barRect.height)
        let fill = NSBezierPath(roundedRect: fillRect, xRadius: 3, yRadius: 3)
        fillColor(for: clamped).setFill()
        fill.fill()

        image.isTemplate = false
        return image
    }

    static func fillColor(for percent: Double) -> NSColor {
        if percent >= 90 { return NSColor.systemRed }
        if percent >= 70 { return NSColor.systemOrange }
        return NSColor.systemGreen
    }
}

enum UsageFormat {
    static func percent(_ value: Double) -> String {
        if value >= 10 || value == 0 { return String(format: "%.0f%%", value) }
        return String(format: "%.1f%%", value)
    }

    static func reset(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func absolute(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func relative(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 15 { return "just now" }
        if seconds < 60 { return "\(Int(seconds))s ago" }
        if seconds < 3600 { return "\(Int(seconds / 60))m ago" }
        return "\(Int(seconds / 3600))h ago"
    }
}
