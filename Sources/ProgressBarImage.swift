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
        formatter.locale = L10n.locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func absolute(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func relative(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 15 { return L10n.t("time.justNow") }
        if seconds < 60 { return L10n.t("time.secondsAgo", Int(seconds)) }
        if seconds < 3600 { return L10n.t("time.minutesAgo", Int(seconds / 60)) }
        return L10n.t("time.hoursAgo", Int(seconds / 3600))
    }

    /// Compact countdown used on the usage cards, e.g. "6 天后" or "5 小时 35 分钟后".
    static func until(_ date: Date) -> String {
        let seconds = max(0, date.timeIntervalSinceNow)
        let totalMinutes = max(1, Int((seconds / 60).rounded()))
        if totalMinutes < 60 {
            return L10n.t("until.minutes", totalMinutes)
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours < 24 {
            if minutes == 0 { return L10n.t("until.hours", hours) }
            return L10n.t("until.hoursMinutes", hours, minutes)
        }
        let days = max(1, Int((seconds / 86_400).rounded()))
        if days < 14 {
            return L10n.t("until.days", days)
        }
        let weeks = max(1, Int((Double(days) / 7).rounded()))
        return L10n.t("until.weeks", weeks)
    }

    static func clock(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        if L10n.locale.identifier.lowercased().hasPrefix("zh") {
            formatter.dateFormat = "M月d日 HH:mm"
        } else {
            formatter.dateFormat = "MMM d, HH:mm"
        }
        return formatter.string(from: date)
    }
}
