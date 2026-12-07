import AppKit

/// Custom status-item view: draws the capsule, owns clicks, tracks refresh hover.
/// Using `statusItem.view` (not NSStatusBarButton) avoids the system fat-capsule highlight.
final class CapsuleBarView: NSView {
    var snapshot: CapsuleRenderer.Snapshot? {
        didSet { needsDisplay = true }
    }

    var isRefreshing = false
    var refreshHovered = false {
        didSet {
            guard oldValue != refreshHovered else { return }
            onRefreshHoverChange?(refreshHovered)
        }
    }

    var onRefresh: (() -> Void)?
    var onOpenMenu: (() -> Void)?
    var onRefreshHoverChange: ((Bool) -> Void)?

    override var isFlipped: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var intrinsicContentSize: NSSize {
        snapshot?.image.size ?? NSSize(width: 80, height: 22)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        // activeAlways: menu-bar extras receive hover even when app is inactive.
        let options: NSTrackingArea.Options = [
            .mouseEnteredAndExited,
            .mouseMoved,
            .activeAlways,
            .inVisibleRect,
        ]
        addTrackingArea(NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image = snapshot?.image else { return }
        let frame = imageFrame()
        image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1)
    }

    override func mouseDown(with event: NSEvent) {
        let pointInImage = pointInImageSpace(from: event)
        if let snapshot, snapshot.showRefresh, !isRefreshing, snapshot.refreshRect.contains(pointInImage) {
            onRefresh?()
        } else {
            onOpenMenu?()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(with: event)
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        refreshHovered = false
    }

    private func updateHover(with event: NSEvent) {
        guard let snapshot, snapshot.showRefresh, !isRefreshing else {
            refreshHovered = false
            return
        }
        refreshHovered = snapshot.refreshRect.contains(pointInImageSpace(from: event))
    }

    private func imageFrame() -> NSRect {
        let size = snapshot?.image.size ?? .zero
        return NSRect(
            x: ((bounds.width - size.width) / 2).rounded(.towardZero),
            y: ((bounds.height - size.height) / 2).rounded(.towardZero),
            width: size.width,
            height: size.height
        )
    }

    private func pointInImageSpace(from event: NSEvent) -> NSPoint {
        let point = convert(event.locationInWindow, from: nil)
        let origin = imageFrame().origin
        return NSPoint(x: point.x - origin.x, y: point.y - origin.y)
    }
}

/// Renders the menu-bar capsule into an image and reports the refresh hit rect.
enum CapsuleRenderer {
    struct Snapshot {
        var image: NSImage
        var width: CGFloat
        /// Refresh hit target in image coordinates (origin bottom-left).
        var refreshRect: NSRect
        var showRefresh: Bool
    }

    private static let barWidth: CGFloat = 44
    private static let barHeight: CGFloat = 5
    private static let edgePad: CGFloat = 3
    private static let hPad: CGFloat = 8
    private static let gap: CGFloat = 6
    private static let height: CGFloat = 22

    private static var refreshIcon: NSImage? = loadRefreshIcon()

    private static var circleSize: CGFloat {
        max(12, height - 2 - (edgePad * 2))
    }

    private static let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.menuBarFont(ofSize: 12),
        .foregroundColor: NSColor.labelColor,
    ]

    static func make(
        percent: Double?,
        title: String,
        showRefresh: Bool,
        refreshing: Bool,
        refreshHovered: Bool = false,
        refreshRotationDegrees: CGFloat = 0
    ) -> Snapshot {
        let titleWidth = ceil((title as NSString).size(withAttributes: titleAttrs).width)
        let refreshExtra = showRefresh ? (gap + circleSize + edgePad) : hPad
        let width = hPad + barWidth + gap + titleWidth + refreshExtra

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { bounds in
            draw(
                in: bounds,
                percent: percent,
                title: title,
                showRefresh: showRefresh,
                refreshing: refreshing,
                refreshHovered: refreshHovered,
                refreshRotationDegrees: refreshRotationDegrees
            )
            return true
        }

        let content = NSRect(x: 0.5, y: 1, width: width - 1, height: height - 2)
        let refreshRect: NSRect
        if showRefresh {
            let circleX = content.maxX - edgePad - circleSize
            refreshRect = NSRect(
                x: circleX - 3,
                y: 0,
                width: width - (circleX - 3),
                height: height
            )
        } else {
            refreshRect = .zero
        }

        return Snapshot(image: image, width: width, refreshRect: refreshRect, showRefresh: showRefresh)
    }

    private static func draw(
        in bounds: NSRect,
        percent: Double?,
        title: String,
        showRefresh: Bool,
        refreshing: Bool,
        refreshHovered: Bool,
        refreshRotationDegrees: CGFloat
    ) {
        let content = bounds.insetBy(dx: 0.5, dy: 1)
        let capsule = NSBezierPath(
            roundedRect: content,
            xRadius: content.height / 2,
            yRadius: content.height / 2
        )
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        capsule.fill()
        NSColor.labelColor.withAlphaComponent(0.18).setStroke()
        capsule.lineWidth = 1
        capsule.stroke()

        var x = content.minX + hPad
        let midY = content.midY

        let barRect = NSRect(x: x, y: midY - barHeight / 2, width: barWidth, height: barHeight)
        let track = NSBezierPath(roundedRect: barRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        NSColor.labelColor.withAlphaComponent(0.20).setFill()
        track.fill()

        if let percent {
            let clamped = min(100, max(0, percent))
            let fillWidth = max(barHeight, barRect.width * CGFloat(clamped / 100))
            let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: fillWidth, height: barRect.height)
            let fill = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
            ProgressBarImage.fillColor(for: clamped).setFill()
            fill.fill()
        }

        x = barRect.maxX + gap
        let titleSize = (title as NSString).size(withAttributes: titleAttrs)
        (title as NSString).draw(
            at: NSPoint(x: x, y: midY - titleSize.height / 2 - 0.5),
            withAttributes: titleAttrs
        )

        guard showRefresh else { return }

        let circleRect = NSRect(
            x: content.maxX - edgePad - circleSize,
            y: content.minY + edgePad,
            width: circleSize,
            height: circleSize
        )
        let circle = NSBezierPath(ovalIn: circleRect.insetBy(dx: 0.5, dy: 0.5))

        let fillAlpha: CGFloat
        let strokeAlpha: CGFloat
        let iconAlpha: CGFloat
        if refreshing {
            fillAlpha = 0.10
            strokeAlpha = 0.36
            iconAlpha = 0.85
        } else if refreshHovered {
            fillAlpha = 0.18
            strokeAlpha = 0.55
            iconAlpha = 1.0
        } else {
            fillAlpha = 0.06
            strokeAlpha = 0.32
            iconAlpha = 1.0
        }

        NSColor.labelColor.withAlphaComponent(fillAlpha).setFill()
        circle.fill()
        NSColor.labelColor.withAlphaComponent(strokeAlpha).setStroke()
        circle.lineWidth = 1
        circle.stroke()

        if let icon = refreshIcon {
            let inset = max(1.2, circleSize * 0.08)
            let drawRect = circleRect.insetBy(dx: inset, dy: inset)
            let tinted = tintedIcon(icon, color: NSColor.white.withAlphaComponent(iconAlpha))

            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: drawRect.midX, yBy: drawRect.midY)
            transform.rotate(byDegrees: refreshRotationDegrees)
            transform.translateX(by: -drawRect.midX, yBy: -drawRect.midY)
            transform.concat()
            tinted.draw(
                in: drawRect,
                from: NSRect(origin: .zero, size: tinted.size),
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]
            )
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func loadRefreshIcon() -> NSImage? {
        if let url = Bundle.main.url(forResource: "refresh-icon", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        let dev = URL(fileURLWithPath: #file)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/refresh-icon.png")
        return NSImage(contentsOf: dev)
    }

    private static func tintedIcon(_ image: NSImage, color: NSColor) -> NSImage {
        let size = image.size
        let out = NSImage(size: size)
        out.lockFocus()
        defer { out.unlockFocus() }
        let rect = NSRect(origin: .zero, size: size)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        rect.fill(using: .sourceIn)
        return out
    }
}

enum RefreshMotion {
    /// Ease-in-out cubic, t in 0...1.
    static func easeInOutCubic(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        if x < 0.5 {
            return 4 * x * x * x
        }
        return 1 - pow(-2 * x + 2, 3) / 2
    }
}
