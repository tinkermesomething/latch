import AppKit
import XCTest
@testable import latch

final class MenuBarIconTests: XCTestCase {

    private struct Px { let r, g, b, a: Double }

    private func pixels(_ state: IconState, dark: Bool, scale: CGFloat = 2) -> [[Px]] {
        let rep = MenuBarIcon.bitmap(state: state, dark: dark, scale: scale)
        return (0..<rep.pixelsHigh).map { y in
            (0..<rep.pixelsWide).map { x in
                let c = rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                return Px(r: c.redComponent, g: c.greenComponent, b: c.blueComponent, a: c.alphaComponent)
            }
        }
    }
    private func opaque(_ p: [[Px]]) -> [Px] { p.flatMap { $0 }.filter { $0.a > 0.9 } }
    private func isReddish(_ p: Px) -> Bool { p.r > 0.8 && p.g < 0.45 && p.b < 0.45 }
    private func isYellowish(_ p: Px) -> Bool { p.r > 0.8 && p.g > 0.7 && p.b < 0.4 }
    private func isOrangish(_ p: Px) -> Bool { p.r > 0.8 && p.g > 0.4 && p.g < 0.7 && p.b < 0.3 }

    func testOnlyOKIsTemplateAndImageHasAllScales() {
        for s in IconState.allCases {
            let img = MenuBarIcon.image(state: s, dark: false)
            XCTAssertEqual(img.isTemplate, s == .ok, "\(s)")
            XCTAssertEqual(img.size, NSSize(width: 18, height: 18))
            XCTAssertEqual(img.representations.count, 3)
            XCTAssertNotNil(img.accessibilityDescription)
        }
    }

    func testOKGlyphIsMonochromeNoBadge() {
        let ink = opaque(pixels(.ok, dark: false))
        XCTAssertGreaterThan(ink.count, 100, "glyph must draw something")
        XCTAssertTrue(ink.allSatisfy { $0.r < 0.05 && $0.g < 0.05 && $0.b < 0.05 }, "template ink is black")
        // template in dark mode is still black — macOS does the tinting
        XCTAssertTrue(opaque(pixels(.ok, dark: true)).allSatisfy { $0.r < 0.05 })
    }

    func testEachStateHasItsOwnBadgeColour() {
        XCTAssertTrue(opaque(pixels(.error,    dark: false)).contains(where: isReddish))
        XCTAssertTrue(opaque(pixels(.degraded, dark: false)).contains(where: isOrangish))
        XCTAssertTrue(opaque(pixels(.disabled, dark: false)).contains(where: isYellowish))
        XCTAssertFalse(opaque(pixels(.ok, dark: false)).contains(where: isReddish))
    }

    func testBadgesDifferInShapeNotJustColour() {
        // Pixel count of badge-coloured area: hollow ring < solid dot; "!" removes white pixels from the dot.
        func area(_ s: IconState, _ f: (Px) -> Bool) -> Int { opaque(pixels(s, dark: false, scale: 4)).filter(f).count }
        let ring = area(.disabled, isYellowish)
        let dot  = area(.degraded, isOrangish)
        XCTAssertLessThan(ring, dot, "disabled is a hollow ring, degraded a solid dot")
        let whiteInError = opaque(pixels(.error, dark: false, scale: 4)).filter { $0.r > 0.95 && $0.g > 0.95 && $0.b > 0.95 }.count
        XCTAssertGreaterThan(whiteInError, 0, "error badge carries a white exclamation mark")
    }

    func testDarkAppearanceUsesLightInkForBadgeStates() {
        let glyph = opaque(pixels(.degraded, dark: true)).filter { !isOrangish($0) }
        XCTAssertGreaterThan(glyph.count, 100)
        XCTAssertTrue(glyph.allSatisfy { $0.r > 0.95 && $0.g > 0.95 && $0.b > 0.95 }, "dark menu bar needs white ink")
        let light = opaque(pixels(.degraded, dark: false)).filter { !isOrangish($0) }
        XCTAssertTrue(light.allSatisfy { $0.r < 0.05 && $0.g < 0.05 && $0.b < 0.05 }, "light menu bar needs black ink")
    }

    func testBadgeKnocksOutGlyphBehindIt() {
        // The separation ring removes glyph pixels, so a badge state has fewer ink pixels than plain.
        func ink(_ s: IconState) -> Int { opaque(pixels(s, dark: false, scale: 4)).filter { $0.r < 0.05 && $0.g < 0.05 && $0.b < 0.05 }.count }
        XCTAssertLessThan(ink(.degraded), ink(.ok))
    }

    func testStaysInsideTheCanvas() {
        // nothing may touch the outer 0 px edge except by design; guards against clipped badges
        let p = pixels(.error, dark: false, scale: 4)
        XCTAssertTrue(p.first!.allSatisfy { $0.a < 0.3 }, "top row clear")
        XCTAssertTrue(p.map { $0.first! }.allSatisfy { $0.a < 0.3 }, "left column clear")
    }

    /// Visual proof for humans: LATCH_ICON_DUMP=/dir swift test --filter testDumpPreview
    func testDumpPreview() throws {
        let env = ProcessInfo.processInfo.environment["LATCH_ICON_DUMP"]
        try XCTSkipUnless(env != nil, "set LATCH_ICON_DUMP to write a preview PNG")
        let dir = try XCTUnwrap(env)
        let S: CGFloat = 8, cell = 34.0, pad = 8.0
        let w = pad * 2 + cell * 4, h = 2 * 30.0 + pad * 3
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * S), pixelsHigh: Int(h * S),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, dark) in [false, true].enumerated() {
            let y = pad + CGFloat(1 - row) * (30 + pad)
            (dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.19, alpha: 1) : NSColor(srgbRed: 0.90, green: 0.90, blue: 0.92, alpha: 1)).setFill()
            NSBezierPath(roundedRect: NSRect(x: pad, y: y, width: cell * 4, height: 30), xRadius: 5, yRadius: 5).fill()
            for (i, st) in IconState.allCases.enumerated() {
                var img = MenuBarIcon.image(state: st, dark: dark)
                if st == .ok {   // simulate the system tint of a template image
                    let tint: NSColor = dark ? .white : .black
                    img = NSImage(size: img.size, flipped: false) { r in
                        MenuBarIcon.image(state: .ok, dark: dark).draw(in: r); tint.setFill(); r.fill(using: .sourceIn); return true }
                }
                img.draw(in: NSRect(x: pad + CGFloat(i) * cell + 8, y: y + 6, width: 18, height: 18))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/app-icon-states.png"))
    }
}
