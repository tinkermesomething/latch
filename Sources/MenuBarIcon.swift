import AppKit

/// Aggregate health of all automations, as shown on the menu bar icon.
enum IconState: Equatable, CaseIterable {
    case ok, disabled, degraded, error

    var badgeColor: NSColor? {
        switch self {
        case .ok:       return nil
        case .disabled: return .systemYellow
        case .degraded: return .systemOrange
        case .error:    return .systemRed
        }
    }

    /// Spoken/tooltip text — status must not depend on colour alone.
    var summary: String {
        switch self {
        case .ok:       return "all automations running"
        case .disabled: return "an automation is disabled"
        case .degraded: return "an automation has an issue"
        case .error:    return "an automation is in error"
        }
    }
}

/// The latch menu bar glyph: three sliders (echoing the app icon) plus a status badge.
///   ok       → plain glyph, a real template image (macOS tints it for light/dark/wallpaper)
///   disabled → hollow ring badge     degraded → solid dot badge     error → dot badge with "!"
/// Badge shapes differ, so colour-blind users can still tell states apart.
///
/// Badge states are pre-rendered into bitmaps per appearance. Drawing them live would let the
/// knockout ring punch through whatever the menu bar draws behind.
enum MenuBarIcon {

    static let pointSize = NSSize(width: 18, height: 18)

    static func image(state: IconState, dark: Bool) -> NSImage {
        let img = NSImage(size: pointSize)
        for scale in [1, 2, 3] as [CGFloat] {
            img.addRepresentation(bitmap(state: state, dark: dark, scale: scale))
        }
        img.isTemplate = (state == .ok)
        img.accessibilityDescription = "latch — \(state.summary)"
        return img
    }

    /// Renders one scale of the glyph. Template (ok) is black-on-clear; others use the appearance's ink.
    static func bitmap(state: IconState, dark: Bool, scale: CGFloat) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(pointSize.width * scale), pixelsHigh: Int(pointSize.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = pointSize

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let gc = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = gc
        // No manual scaleBy: a context made from a bitmap rep already maps points → pixels via rep.size.
        let ctx = gc.cgContext

        let ink: NSColor = (state == .ok || !dark) ? .black : .white
        draw(state: state, ink: ink, ctx: ctx)
        return rep
    }

    // MARK: - Drawing (points; origin bottom-left)

    private static func draw(state: IconState, ink: NSColor, ctx: CGContext) {
        ink.setFill()

        // Three tracks with offset knobs. Each knob is ringed by a clear gap so it reads as a bead.
        let ys: [CGFloat] = [14, 9, 4]
        // Bottom knob sits left of the badge zone (x > ~8) so the badge never bites it.
        let kx: [CGFloat] = [12, 7, 5.5]
        for i in 0..<3 {
            NSBezierPath(roundedRect: NSRect(x: 1.5, y: ys[i] - 0.7, width: 15, height: 1.4),
                         xRadius: 0.7, yRadius: 0.7).fill()
            clear(ctx) { NSBezierPath(ovalIn: NSRect(x: kx[i] - 2.8, y: ys[i] - 2.8, width: 5.6, height: 5.6)).fill() }
            NSBezierPath(ovalIn: NSRect(x: kx[i] - 2.0, y: ys[i] - 2.0, width: 4.0, height: 4.0)).fill()
        }

        guard let color = state.badgeColor else { return }
        let d: CGFloat = state == .error ? 8.5 : 7
        let b = NSRect(x: 18 - d, y: 0, width: d, height: d)
        // Separation ring. The larger error badge needs a wider gap, or a sliver of the middle track pokes out above it.
        let gap: CGFloat = state == .error ? 2.2 : 1.5
        clear(ctx) { NSBezierPath(ovalIn: b.insetBy(dx: -gap, dy: -gap)).fill() }

        switch state {
        case .disabled:
            color.setStroke()
            let ring = NSBezierPath(ovalIn: b.insetBy(dx: 0.9, dy: 0.9)); ring.lineWidth = 1.7; ring.stroke()
        case .degraded:
            color.setFill(); NSBezierPath(ovalIn: b).fill()
        case .error:
            color.setFill(); NSBezierPath(ovalIn: b).fill()
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(x: b.midX - 0.7, y: b.minY + 3.3, width: 1.4, height: 3.2),
                         xRadius: 0.7, yRadius: 0.7).fill()
            NSBezierPath(ovalIn: NSRect(x: b.midX - 0.75, y: b.minY + 1.5, width: 1.5, height: 1.5)).fill()
        case .ok:
            break
        }
    }

    private static func clear(_ ctx: CGContext, _ body: () -> Void) {
        ctx.saveGState(); ctx.setBlendMode(.clear); body(); ctx.restoreGState()
    }
}
