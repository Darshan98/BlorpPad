import Cocoa

// The level card. Scenes are drawn on a 300x100 canvas with y pointing down.
// t is the level (0...1), clock is seconds and keeps small things moving.
typealias RGB = (CGFloat, CGFloat, CGFloat)
func rgb(_ h: UInt32) -> RGB { (CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255) }
func ns(_ c: RGB, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: a) }
func hex(_ h: UInt32, _ a: CGFloat = 1) -> NSColor { ns(rgb(h), a) }
func clamp(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }
func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
func mix(_ a: UInt32, _ b: UInt32, _ t: CGFloat) -> NSColor {
    let x = rgb(a), y = rgb(b), k = clamp(t)
    return ns((lerp(x.0, y.0, k), lerp(x.1, y.1, k), lerp(x.2, y.2, k)))
}
func mix3(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ t: CGFloat) -> NSColor { t < 0.5 ? mix(a, b, t * 2) : mix(b, c, t * 2 - 1) }
func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }

func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor, _ r: CGFloat = 0) {
    c.setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill()
}
func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ c: NSColor, turn: CGFloat = 0, about: NSPoint = .zero) {
    let p = NSBezierPath(ovalIn: NSRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    if turn != 0 {
        let m = NSAffineTransform()
        m.translateX(by: about.x, yBy: about.y); m.rotate(byDegrees: turn); m.translateX(by: -about.x, yBy: -about.y)
        p.transform(using: m as AffineTransform)
    }
    c.setFill(); p.fill()
}
func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: NSColor) { oval(x, y, r, r, c) }
func shape(_ fill: NSColor?, _ stroke: NSColor? = nil, _ width: CGFloat = 0, _ build: (NSBezierPath) -> Void) {
    let p = NSBezierPath(); build(p)
    if let fill { fill.setFill(); p.fill() }
    if let stroke { p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round; stroke.setStroke(); p.stroke() }
}
func poly(_ pts: [(CGFloat, CGFloat)], fill: NSColor? = nil, stroke: NSColor? = nil, _ width: CGFloat = 0) {
    shape(fill, stroke, width) { p in
        p.move(to: pt(pts[0].0, pts[0].1)); pts.dropFirst().forEach { p.line(to: pt($0.0, $0.1)) }
        if fill != nil { p.close() }
    }
}
let ink = hex(0x2A2333)

// brightness: moon sets, sun rises, windows light up one by one
func drawCity(_ t: CGFloat, _ clock: CGFloat) {
    box(0, 0, 300, 100, mix3(0x10163A, 0xE08A6B, 0x9FD4F5, t))
    for i in 0..<18 {
        let f = CGFloat(i), twinkle = 0.65 + 0.35 * sin(clock * 2 + f * 1.7)
        dot(CGFloat((i * 47) % 296), CGFloat((i * 13) % 40 + 5), 1.2, hex(0xFFFFFF, clamp(1 - t * 2.4) * twinkle))
    }
    dot(48, lerp(22, 130, t), 10, hex(0xFFF3C4))
    let sunY = lerp(125, 24, t)
    dot(205, sunY, 21 + sin(clock * 2), hex(0xFFC93D, 0.3)); dot(205, sunY, 15, hex(0xFFC93D))
    let towers: [(CGFloat, CGFloat, CGFloat)] = [(0, 56, 29), (31, 36, 27), (60, 63, 27), (89, 44, 29), (120, 22, 29), (151, 54, 27), (180, 40, 29.5), (209, 61, 27), (238, 46, 29), (269, 60, 31)]
    let wall = mix(0x1B2047, 0x56608F, t), off = rgb(0x2B3163), offDay = rgb(0x46507E), lit = rgb(0xFFE27A)
    poly([(134, 22), (134, 9)], stroke: wall, 2)
    dot(134, 8, 2, hex(0xEF5B5B, 0.45 + 0.55 * abs(sin(clock * 2))))
    for (b, tower) in towers.enumerated() {
        box(tower.0, tower.1, tower.2, 100 - tower.1, wall)
        var r = 0
        while tower.1 + 6 + CGFloat(r) * 12 < 84 {
            for c in 0..<2 {
                let on = clamp(t * 10.5 - CGFloat((b * 7 + r * 3 + c * 5) % 10))   // each window has its own turn
                let dim = (lerp(off.0, offDay.0, t), lerp(off.1, offDay.1, t), lerp(off.2, offDay.2, t))
                box(tower.0 + 6 + CGFloat(c) * 10, tower.1 + 6 + CGFloat(r) * 12, 6, 7,
                     ns((lerp(dim.0, lit.0, on), lerp(dim.1, lit.1, on), lerp(dim.2, lit.2, on))), 1)
            }
            r += 1
        }
    }
    if t > 0.4 {
        for i in 0..<3 {
            let f = CGFloat(i), x = lerp(-30, 72 + f * 17, clamp((t - 0.4) * 2.5)), y = 13 + f * 6 + sin(clock * 2 + f) * 1.5
            let flap = 3 + 2 * sin(clock * 9 + f)
            shape(nil, ink, 1.7) { p in
                p.move(to: pt(x, y)); p.curve(to: pt(x + 6, y), controlPoint: pt(x + 3, y - flap))
                p.curve(to: pt(x + 12, y), controlPoint: pt(x + 9, y - flap))
            }
        }
    }
}

// volume: the bird opens up, the glass cracks and finally shatters
func drawOpera(_ t: CGFloat, _ clock: CGFloat, shatter: CGFloat) {
    let pink = hex(0xED93B1), gold = hex(0xF5A623), glass = hex(0xCFE8F5)
    box(0, 0, 300, 100, hex(0x40162F))
    poly([(66, 0), (20, 100), (112, 100)], fill: hex(0xFFEBBE, 0.06 + 0.16 * t))
    oval(64, 95, 48, 5, hex(0x2A0C1E))
    for i in 0..<12 { dot(CGFloat(i) * 27 + 2, 0, 13, hex(0x8C2444)); }
    let sway = t > 0.01 ? sin(clock * 5) * (0.5 + t) : 0
    poly([(58, 86), (58, 95)], stroke: gold, 3); poly([(68, 86), (68, 95)], stroke: gold, 3)
    oval(62, 68, 22 + 6 * t + sway * 0.5, 23, pink)
    let hx = 68 + sway, hy: CGFloat = 40
    shape(hex(0xC2455E)) { p in
        p.move(to: pt(hx - 7, hy - 12)); p.curve(to: pt(hx - 3, hy - 24), controlPoint: pt(hx - 11, hy - 21))
        p.curve(to: pt(hx + 1, hy - 19), controlPoint: pt(hx - 3, hy - 19)); p.curve(to: pt(hx + 8, hy - 23), controlPoint: pt(hx + 3, hy - 25))
        p.curve(to: pt(hx + 2, hy - 12), controlPoint: pt(hx + 7, hy - 16)); p.close()
    }
    dot(hx, hy, 15, pink)
    poly([(hx + 12, hy - 3), (hx + 26, hy - 2 - 13 * t), (hx + 13, hy + 3)], fill: gold)
    poly([(hx + 12, hy + 2), (hx + 24, hy + 4 + 10 * t), (hx + 10, hy + 7)], fill: gold)
    if t > 0.6 {
        shape(nil, ink, 2.4) { p in p.move(to: pt(hx, hy - 2)); p.curve(to: pt(hx + 8, hy - 2), controlPoint: pt(hx + 4, hy - 8)) }
    } else if t <= 0.01 {
        poly([(hx, hy - 2), (hx + 7, hy - 2)], stroke: ink, 2.2)
    } else { dot(hx + 4, hy - 3, 2.6, ink) }
    oval(51, 70, 10, 14, hex(0xD4537E), turn: 20 + 50 * t + sway * 3, about: pt(52, 60))
    // each sound wave fades in as the level passes it
    for i in 0..<6 {
        let f = CGFloat(i), a = clamp(t * 6.5 - f) * (0.7 + 0.3 * sin(clock * 10 - f)), x = 106 + f * 13
        shape(nil, hex(0xFAC775, a), 2.6) { p in p.move(to: pt(x, 36 - f * 2)); p.curve(to: pt(x, 56 + f * 2), controlPoint: pt(x + 8, 46)) }
    }
    let gx: CGFloat = 212
    if shatter > 0 {
        poly([(gx, 78), (gx, 90)], stroke: glass, 3)
        poly([(gx - 12, 90), (gx + 12, 90)], stroke: glass, 3)
        for i in 0..<14 {
            let f = CGFloat(i), angle = f * 2.4, go = 1 - pow(1 - shatter, 2)
            let x = gx + cos(angle) * (10 + CGFloat((i * 7) % 26)) * go, y = min(88, 50 + sin(angle) * 24 * go + 22 * shatter * shatter)
            let s = 3 + f.truncatingRemainder(dividingBy: 3), spin = angle + shatter * 5
            poly([(x + cos(spin) * s, y + sin(spin) * s), (x + cos(spin + 2) * s, y + sin(spin + 2) * s), (x + cos(spin + 4.4) * s, y + sin(spin + 4.4) * s)], fill: glass)
        }
    } else {
        let x = gx + (t > 0.35 ? sin(clock * 45) * 2 * t : 0)
        shape(hex(0xCFE8F5, 0.35), glass, 2.5) { p in
            p.move(to: pt(x - 16, 36)); p.line(to: pt(x + 16, 36)); p.curve(to: pt(x, 66), controlPoint: pt(x + 16, 64))
            p.curve(to: pt(x - 16, 36), controlPoint: pt(x - 16, 64)); p.close()
        }
        poly([(x, 66), (x, 90)], stroke: glass, 3); poly([(x - 12, 90), (x + 12, 90)], stroke: glass, 3)
        if t > 0.4 { poly([(x - 8, 38), (x - 3, 47), (x - 7, 53)], stroke: .white, 1.8) }
        if t > 0.6 { poly([(x + 10, 38), (x + 4, 48), (x + 9, 54)], stroke: .white, 1.8) }
        if t > 0.78 { poly([(x - 3, 47), (x + 4, 48), (x, 60)], stroke: .white, 1.8) }
    }
}

final class HUDView: NSView {
    var level: CGFloat = 0, clock: CGFloat = 0, shatter: CGFloat = 0, brightness = false
    override var isFlipped: Bool { true }

    override func draw(_ r: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 300, height: 100), xRadius: 18, yRadius: 18).addClip()
        if brightness { drawCity(level, clock) } else { drawOpera(level, clock, shatter: shatter) }
        let text = "\(Int((level * 100).rounded()))%" as NSString
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .semibold), .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: style)
        box(290 - size.width - 14, 9, size.width + 14, 22, NSColor(white: 0.05, alpha: 0.6), 11)
        text.draw(at: pt(290 - size.width - 7, 20 - size.height / 2), withAttributes: style)
        box(14, 90, 272, 5, NSColor(white: 0.05, alpha: 0.5), 2.5)
        if level > 0.005 { box(14, 90, max(5, 272 * level), 5, .white, 2.5) }
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class HUD {
    // drawn at 300x100, shown at 80% of that
    let view: HUDView = { let v = HUDView(frame: NSRect(x: 0, y: 0, width: 240, height: 80)); v.setBoundsSize(NSSize(width: 300, height: 100)); return v }()
    lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.level = .statusBar; p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = view
        return p
    }()
    var target: CGFloat = 0, broken: Date?, timer: Timer?, hideAt = Date.distantPast
    let started = Date()

    func show(_ level: Float, brightness: Bool) {
        target = CGFloat(level)
        hideAt = Date().addingTimeInterval(1.2)
        if timer == nil || view.brightness != brightness {   // new slide: start from the real level
            view.level = target; view.brightness = brightness
            broken = target > 0.92 ? .distantPast : nil
        }
        if timer == nil {
            if let s = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: s.maxX - 264, y: s.maxY - 100)) }
            tick()
            panel.orderFrontRegardless()
            let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    // only runs while the card is on screen
    func tick() {
        if Date() > hideAt { timer?.invalidate(); timer = nil; panel.orderOut(nil); return }
        view.level += (target - view.level) * 0.4
        if abs(target - view.level) < 0.002 { view.level = target }
        view.clock = CGFloat(Date().timeIntervalSince(started))
        if view.level > 0.92 { broken = broken ?? Date() } else if view.level < 0.88 { broken = nil }
        view.shatter = broken.map { clamp(CGFloat(Date().timeIntervalSince($0) / 0.6) + 0.02) } ?? 0
        view.needsDisplay = true
    }
}
