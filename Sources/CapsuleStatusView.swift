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
    var onPressChange: ((Bool) -> Void)?
    var onWindowReady: (() -> Void)?
    /// When the capsule is painted by the window-sized chrome view, this view only handles clicks.
    var drawsCapsule = true
    /// Status-item window height. The bar draws to this, not the 22 pt thickness.
    var fittedHeight: CGFloat = CapsuleRenderer.viewHeight

    override var allowsVibrancy: Bool { false }

    override var isFlipped: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: snapshot?.width ?? 80, height: fittedHeight)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowReady?()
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
        guard drawsCapsule, let image = snapshot?.image else { return }
        clipsToBounds = false
        superview?.clipsToBounds = false
        let frame = image.size == bounds.size ? bounds : imageFrame()
        image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1)
    }

    override func mouseDown(with event: NSEvent) {
        onPressChange?(true)
        let pointInImage = pointInImageSpace(from: event)
        if let snapshot, snapshot.showRefresh, !isRefreshing, snapshot.refreshRect.contains(pointInImage) {
            onRefresh?()
        } else {
            onOpenMenu?()
        }
    }

    override func mouseUp(with event: NSEvent) {
        onPressChange?(false)
        // The status item can re-apply its highlight after the click finishes.
        DispatchQueue.main.async { [weak self] in
            self?.onPressChange?(false)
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

/// Paints the capsule across the whole status-item window.
/// The status bar keeps the click view at the 22 pt thickness, so this view owns the drawing.
final class CapsuleChromeView: NSView {
    var image: NSImage? {
        didSet { needsDisplay = true }
    }

    override var allowsVibrancy: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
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

    struct Segment {
        var name: String
        var percent: Double?
        var value: String
    }

    private static let barWidth: CGFloat = 22
    private static let barHeight: CGFloat = 4
    private static let edgePad: CGFloat = 3
    private static let hPad: CGFloat = 9
    private static let gap: CGFloat = 4
    private static let segmentGap: CGFloat = 8
    static let viewHeight: CGFloat = 22
    private static let height: CGFloat = viewHeight

    private static var refreshIcon: NSImage? = loadRefreshIcon()

    private static var circleSize: CGFloat {
        max(12, height - 2 - (edgePad * 2))
    }

    static func contentWidth(segments: [Segment], showRefresh: Bool) -> CGFloat {
        let items = segments.isEmpty
            ? [Segment(name: "", percent: nil, value: L10n.t("capsule.fallback"))]
            : segments
        var width = hPad
        for (index, segment) in items.enumerated() {
            if index > 0 { width += segmentGap }
            if !segment.name.isEmpty {
                width += ceil((segment.name as NSString).size(withAttributes: nameAttrs).width) + gap
            }
            width += barWidth + gap
            width += ceil((segment.value as NSString).size(withAttributes: titleAttrs).width)
        }
        width += showRefresh ? (gap + circleSize + edgePad) : hPad
        return width
    }

    private static let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
        .foregroundColor: NSColor.labelColor,
    ]

    private static let nameAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.menuBarFont(ofSize: 11),
        .foregroundColor: NSColor.labelColor.withAlphaComponent(0.72),
    ]

    static func make(
        segments: [Segment],
        showRefresh: Bool,
        refreshing: Bool,
        refreshHovered: Bool = false,
        refreshRotationDegrees: CGFloat = 0,
        emphasized: Bool = false,
        appearance: NSAppearance = NSAppearance.currentDrawing(),
        canvasSize: NSSize? = nil,
        horizontalBleed: CGFloat = 0
    ) -> Snapshot {
        let items = segments.isEmpty
            ? [Segment(name: "", percent: nil, value: L10n.t("capsule.fallback"))]
            : segments
        let width = contentWidth(segments: items, showRefresh: showRefresh)
        let canvas = canvasSize ?? NSSize(width: width, height: height)
        let bleed = max(0, horizontalBleed)

        let image = NSImage(size: canvas, flipped: false) { bounds in
            appearance.performAsCurrentDrawingAppearance {
                draw(
                    in: bounds,
                    segments: items,
                    showRefresh: showRefresh,
                    refreshing: refreshing,
                    refreshHovered: refreshHovered,
                    refreshRotationDegrees: refreshRotationDegrees,
                    emphasized: emphasized,
                    horizontalBleed: bleed
                )
            }
            return true
        }

        let content = NSRect(x: bleed + 0.5, y: 1, width: width - 1, height: canvas.height - 2)
        let refreshRect: NSRect
        if showRefresh {
            let circleX = content.maxX - edgePad - circleSize
            refreshRect = NSRect(
                x: circleX - 3,
                y: 0,
                width: canvas.width - (circleX - 3),
                height: canvas.height
            )
        } else {
            refreshRect = .zero
        }

        return Snapshot(image: image, width: width, refreshRect: refreshRect, showRefresh: showRefresh)
    }

    private static func draw(
        in bounds: NSRect,
        segments: [Segment],
        showRefresh: Bool,
        refreshing: Bool,
        refreshHovered: Bool,
        refreshRotationDegrees: CGFloat,
        emphasized: Bool,
        horizontalBleed: CGFloat
    ) {
        let capsuleRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let capsule = NSBezierPath(
            roundedRect: capsuleRect,
            xRadius: capsuleRect.height / 2,
            yRadius: capsuleRect.height / 2
        )
        NSColor.labelColor.withAlphaComponent(emphasized ? 0.18 : 0.06).setFill()
        capsule.fill()
        NSColor.labelColor.withAlphaComponent(emphasized ? 0.22 : 0.08).setStroke()
        capsule.lineWidth = 0.5
        capsule.stroke()

        let content = NSRect(
            x: horizontalBleed + 0.5,
            y: 1,
            width: max(0, bounds.width - horizontalBleed * 2 - 1),
            height: bounds.height - 2
        )
        var x = content.minX + hPad
        let midY = content.midY

        for (index, segment) in segments.enumerated() {
            if index > 0 { x += segmentGap }
            if !segment.name.isEmpty {
                let nameSize = (segment.name as NSString).size(withAttributes: nameAttrs)
                (segment.name as NSString).draw(
                    at: NSPoint(x: x, y: midY - nameSize.height / 2 - 0.5),
                    withAttributes: nameAttrs
                )
                x += ceil(nameSize.width) + gap
            }

            let barRect = NSRect(x: x, y: midY - barHeight / 2, width: barWidth, height: barHeight)
            let track = NSBezierPath(roundedRect: barRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
            NSColor.labelColor.withAlphaComponent(0.14).setFill()
            track.fill()

            if let percent = segment.percent {
                let clamped = min(100, max(0, percent))
                let fillWidth = max(barHeight, barRect.width * CGFloat(clamped / 100))
                let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: fillWidth, height: barRect.height)
                let fill = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
                ProgressBarImage.fillColor(for: clamped).setFill()
                fill.fill()
            }

            x = barRect.maxX + gap
            let titleSize = (segment.value as NSString).size(withAttributes: titleAttrs)
            (segment.value as NSString).draw(
                at: NSPoint(x: x, y: midY - titleSize.height / 2 - 0.5),
                withAttributes: titleAttrs
            )
            x += ceil(titleSize.width)
        }

        guard showRefresh else { return }

        let circleRect = NSRect(
            x: content.maxX - edgePad - circleSize,
            y: content.midY - circleSize / 2,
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
            let tinted = tintedIcon(icon, color: NSColor.labelColor.withAlphaComponent(iconAlpha))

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
