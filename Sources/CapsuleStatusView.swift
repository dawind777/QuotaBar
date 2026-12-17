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

    private static let ringSize: CGFloat = 16
    private static let ringLineWidth: CGFloat = 1.8
    private static let edgePad: CGFloat = 3
    private static let hPad: CGFloat = 9
    private static let gap: CGFloat = 3
    private static let segmentGap: CGFloat = 12
    static let viewHeight: CGFloat = 22
    private static let height: CGFloat = viewHeight
    private static let maxCapsuleHeight: CGFloat = 22

    private static let refreshPadX: CGFloat = 5
    private static let refreshHeight: CGFloat = 16

    private static var refreshLabel: String { L10n.t("menu.refresh") }

    private static let refreshTextAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.menuBarFont(ofSize: 10.5),
        .foregroundColor: NSColor.white,
    ]

    private static var refreshButtonWidth: CGFloat {
        ceil((refreshLabel as NSString).size(withAttributes: refreshTextAttrs).width) + refreshPadX * 2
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
            width += ringSize
        }
        width += showRefresh ? (segmentGap + refreshButtonWidth + edgePad) : hPad
        return width
    }

    private static let ringNumberAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 7.0, weight: .semibold),
        .foregroundColor: NSColor.white,
    ]

    private static let ringNumberCompactAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 5.8, weight: .semibold),
        .foregroundColor: NSColor.white,
    ]

    private static let nameAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.menuBarFont(ofSize: 11),
        .foregroundColor: NSColor.white,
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
            let btnX = content.maxX - edgePad - refreshButtonWidth
            refreshRect = NSRect(
                x: btnX - 2,
                y: 0,
                width: canvas.width - (btnX - 2),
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
        let capsuleHeight = max(18, min(bounds.height - 6, maxCapsuleHeight))
        let capsuleY = ((bounds.height - capsuleHeight) / 2).rounded()
        let sideInset = max(horizontalBleed, 3) + 0.5
        let capsuleRect = NSRect(
            x: sideInset,
            y: capsuleY,
            width: max(0, bounds.width - sideInset * 2),
            height: capsuleHeight
        )
        let capsule = NSBezierPath(
            roundedRect: capsuleRect,
            xRadius: capsuleRect.height / 2,
            yRadius: capsuleRect.height / 2
        )

        // Tactile glass gradient: brighter frosted sheen at top, deeper translucent body below.
        let topAlpha: CGFloat = emphasized ? 0.28 : 0.20
        let bottomAlpha: CGFloat = emphasized ? 0.12 : 0.06
        if let gradient = NSGradient(
            starting: NSColor.white.withAlphaComponent(topAlpha),
            ending: NSColor.white.withAlphaComponent(bottomAlpha)
        ) {
            gradient.draw(in: capsule, angle: -90)
        } else {
            NSColor.white.withAlphaComponent(bottomAlpha).setFill()
            capsule.fill()
        }

        // Specular outer glass rim.
        NSColor.white.withAlphaComponent(emphasized ? 0.44 : 0.32).setStroke()
        capsule.lineWidth = 0.6
        capsule.stroke()

        // Delicate inner top highlight for 3D glass depth.
        let innerRect = capsuleRect.insetBy(dx: 0.75, dy: 0.75)
        let innerPath = NSBezierPath(
            roundedRect: innerRect,
            xRadius: innerRect.height / 2,
            yRadius: innerRect.height / 2
        )
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: innerRect.minX, y: innerRect.midY, width: innerRect.width, height: innerRect.height / 2 + 1)).addClip()
        NSColor.white.withAlphaComponent(emphasized ? 0.30 : 0.22).setStroke()
        innerPath.lineWidth = 0.75
        innerPath.stroke()
        NSGraphicsContext.restoreGraphicsState()

        let content = NSRect(
            x: horizontalBleed + 0.5,
            y: capsuleRect.minY,
            width: max(0, bounds.width - horizontalBleed * 2 - 1),
            height: capsuleRect.height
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

            let ringRect = NSRect(x: x, y: midY - ringSize / 2, width: ringSize, height: ringSize)
            let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
            let radius = (ringSize - ringLineWidth) / 2

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360, clockwise: false)
            track.lineWidth = ringLineWidth
            NSColor.white.withAlphaComponent(0.22).setStroke()
            track.stroke()

            let ringText: String
            if let percent = segment.percent {
                let clamped = min(100, max(0, percent))
                if clamped > 0 {
                    let sweep = max(6, 360 * CGFloat(clamped / 100))
                    let arc = NSBezierPath()
                    arc.appendArc(
                        withCenter: center,
                        radius: radius,
                        startAngle: 90,
                        endAngle: 90 - sweep,
                        clockwise: true
                    )
                    arc.lineWidth = ringLineWidth
                    arc.lineCapStyle = .round
                    ProgressBarImage.fillColor(for: clamped).setStroke()
                    arc.stroke()
                }
                ringText = "\(Int(clamped.rounded()))"
            } else {
                ringText = "—"
            }

            let numAttrs = ringText.count >= 3 ? ringNumberCompactAttrs : ringNumberAttrs
            let numSize = (ringText as NSString).size(withAttributes: numAttrs)
            (ringText as NSString).draw(
                at: NSPoint(x: center.x - numSize.width / 2, y: center.y - numSize.height / 2 - 0.3),
                withAttributes: numAttrs
            )

            x = ringRect.maxX
        }

        guard showRefresh else { return }

        let btnWidth = refreshButtonWidth
        let btnRect = NSRect(
            x: content.maxX - edgePad - btnWidth,
            y: content.midY - refreshHeight / 2,
            width: btnWidth,
            height: refreshHeight
        )
        let btnPath = NSBezierPath(
            roundedRect: btnRect,
            xRadius: refreshHeight / 2,
            yRadius: refreshHeight / 2
        )

        let fillAlpha: CGFloat
        let textAlpha: CGFloat
        if refreshing {
            fillAlpha = 0.10
            textAlpha = 0.55
        } else if refreshHovered {
            fillAlpha = 0.24
            textAlpha = 1.0
        } else {
            fillAlpha = 0.12
            textAlpha = 0.92
        }

        NSColor.white.withAlphaComponent(fillAlpha).setFill()
        btnPath.fill()

        var attrs = refreshTextAttrs
        attrs[.foregroundColor] = NSColor.white.withAlphaComponent(textAlpha)
        let textSize = (refreshLabel as NSString).size(withAttributes: attrs)
        (refreshLabel as NSString).draw(
            at: NSPoint(x: btnRect.midX - textSize.width / 2, y: btnRect.midY - textSize.height / 2 - 0.5),
            withAttributes: attrs
        )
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
