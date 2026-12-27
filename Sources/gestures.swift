import Foundation

// Pure gesture recogniser. x and y run 0...1 from the bottom left of the trackpad.
struct Touch { var id: Int32; var x: Double; var y: Double }
enum Side { case left, right }
enum Event: Equatable {
    case slideBegan(Side), slide(Side, Double /* change since activation */), slideEnded
    case cornerDoubleTap(Side), topDoubleTap
}

// Gestures need a double tap: tap, then touch the same zone again (and slide, for the edges).
struct Recogniser {
    static let edge = 0.10, edgeTop = 0.74, cornerWidth = 0.18, cornerBottom = 0.80
    static let tapLength = 0.25, gap = 0.35, stillness = 0.03
    // corner and top zones are tap only; the others slide
    struct Zone: Equatable { var side: Side; var corner: Bool; var top = false }
    private enum State {
        case idle, ignore
        case first(Zone, Touch, Double)          // first touch in a zone, may become a tap
        case second(Zone, Touch, Double)         // second touch, waiting to move or lift
        case sliding(Side, Int32, Double)
    }
    private var state = State.idle
    private var tapped: (zone: Zone, at: Double)?

    var active: Bool {
        switch state {
        case .second(let z, _, _): return !z.corner
        case .sliding: return true
        default: return false
        }
    }
    // no normal clicks in the zones: covers presses, and the clicks tap-to-click sends after a lift
    private(set) var swallowClicksUntil = 0.0

    static func zone(_ t: Touch) -> Zone? {
        if abs(t.x - 0.5) < 0.12 && t.y > 0.86 { return Zone(side: .left, corner: true, top: true) }
        let side: Side = t.x < 0.5 ? .left : .right
        let fromSide = min(t.x, 1 - t.x)
        if fromSide < cornerWidth && t.y > cornerBottom { return Zone(side: side, corner: true) }
        if fromSide < edge && t.y < edgeTop { return Zone(side: side, corner: false) }
        return nil
    }

    mutating func update(_ touches: [Touch], at time: Double) -> [Event] {
        if touches.isEmpty {
            defer { state = .idle }
            switch state {
            case .first(let z, _, let began) where time - began < Self.tapLength:
                tapped = (z, time)
                swallowClicksUntil = time + Self.gap
            case .second(let z, _, let began) where time - began < Self.tapLength:
                swallowClicksUntil = time + Self.gap
                return z.top ? [.topDoubleTap] : z.corner ? [.cornerDoubleTap(z.side)] : [.slideEnded]
            case .second(let z, _, _) where !z.corner: return [.slideEnded]
            case .sliding: return [.slideEnded]
            default: break
            }
            return []
        }
        // two or more fingers are macOS gestures
        if touches.count > 1 {
            let wasActive = active
            state = .ignore; tapped = nil
            return wasActive ? [.slideEnded] : []
        }
        let t = touches[0]
        if Self.zone(t) != nil { swallowClicksUntil = time + Self.gap }
        switch state {
        case .idle:
            defer { tapped = nil }
            guard let z = Self.zone(t) else { state = .ignore; break }
            if let last = tapped, last.zone == z, time - last.at < Self.gap {
                state = .second(z, t, time)
                if !z.corner { return [.slideBegan(z.side)] }
            } else {
                state = .first(z, t, time)
            }
        case .first(_, let start, _):
            if t.id != start.id || hypot(t.x - start.x, t.y - start.y) > Self.stillness { state = .ignore }
        case .second(let z, let start, _):
            if t.id != start.id { state = .ignore; return z.corner ? [] : [.slideEnded] }
            let dx = abs(t.x - start.x), dy = abs(t.y - start.y)
            if z.corner { if hypot(dx, dy) > Self.stillness { state = .ignore } }
            else if dx > 0.06 { state = .ignore; return [.slideEnded] }
            else if dy > 0.015 { state = .sliding(z.side, t.id, t.y) }
        case .sliding(let side, let id, let origin):
            if t.id != id { state = .ignore; return [.slideEnded] }
            return [.slide(side, t.y - origin)]
        case .ignore: break
        }
        return []
    }
}
