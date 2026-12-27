import Foundation

// Pure gesture recogniser. x and y run 0...1 from the bottom left of the trackpad.
struct Touch { var id: Int32; var x: Double; var y: Double }

enum Zone: String, CaseIterable, Codable {
    case leftEdge, rightEdge, topLeft, topCentre, topRight, bottomLeft, bottomCentre, bottomRight
    var isEdge: Bool { self == .leftEdge || self == .rightEdge }
}
enum Trigger: String, CaseIterable, Codable { case doubleTap, tripleTap, hold }

enum Event: Equatable {
    case slideBegan(Zone), slide(Zone, Double /* change since activation */), slideEnded
    case fired(Zone)
}

// Edges need a tap, then a touch that slides. The other zones use their own trigger.
struct Recogniser {
    static let edge = 0.10, edgeTop = 0.74, cornerWidth = 0.18, cornerBottom = 0.80, cornerTop = 0.20
    static let tapLength = 0.25, gap = 0.35, stillness = 0.03, holdTime = 0.6

    // zones that have an action, and how each one is triggered. Anything else is ordinary trackpad.
    var enabled: [Zone: Trigger]

    private enum State {
        case idle, ignore
        case tapping(Zone, Touch, Double, Int)   // a touch that may be a tap or a hold, and its number in the run
        case armed(Zone, Touch, Double)          // edge: second touch, waiting to move or lift
        case sliding(Zone, Int32, Double)
    }
    private var state = State.idle
    private var tapped: (zone: Zone, at: Double, count: Int)?

    init(_ enabled: [Zone: Trigger]) { self.enabled = enabled }

    var active: Bool {
        switch state {
        case .armed, .sliding: return true
        default: return false
        }
    }
    // no normal clicks in the zones: covers presses, and the clicks tap-to-click sends after a lift
    private(set) var swallowClicksUntil = 0.0

    func zone(_ t: Touch) -> Zone? {
        let left = t.x < 0.5, fromSide = min(t.x, 1 - t.x), middle = abs(t.x - 0.5) < 0.12
        var found: [Zone] = []
        if middle && t.y > 0.86 { found.append(.topCentre) }
        if middle && t.y < 0.14 { found.append(.bottomCentre) }
        if fromSide < Self.cornerWidth && t.y > Self.cornerBottom { found.append(left ? .topLeft : .topRight) }
        if fromSide < Self.cornerWidth && t.y < Self.cornerTop { found.append(left ? .bottomLeft : .bottomRight) }
        if fromSide < Self.edge && t.y < Self.edgeTop { found.append(left ? .leftEdge : .rightEdge) }
        // a switched-off corner hands its space back to the edge
        return found.first { enabled[$0] != nil }
    }

    mutating func update(_ touches: [Touch], at time: Double) -> [Event] {
        if touches.isEmpty {
            defer { state = .idle }
            switch state {
            case .tapping(let z, _, let began, let n) where time - began < Self.tapLength:
                swallowClicksUntil = time + Self.gap
                let need = enabled[z] == .tripleTap ? 3 : 2
                if !z.isEdge && enabled[z] != .hold && n >= need { return [.fired(z)] }
                if enabled[z] != .hold { tapped = (z, time, n) }
            case .armed(_, _, let began):
                if time - began < Self.tapLength { swallowClicksUntil = time + Self.gap }
                return [.slideEnded]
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
        if zone(t) != nil { swallowClicksUntil = time + Self.gap }
        switch state {
        case .idle:
            defer { tapped = nil }
            guard let z = zone(t) else { state = .ignore; break }
            var n = 1
            if let last = tapped, last.zone == z, time - last.at < Self.gap { n = last.count + 1 }
            if z.isEdge && n == 2 { state = .armed(z, t, time); return [.slideBegan(z)] }
            state = .tapping(z, t, time, n)
        case .tapping(let z, let start, let began, _):
            if t.id != start.id || hypot(t.x - start.x, t.y - start.y) > Self.stillness { state = .ignore }
            else if enabled[z] == .hold && time - began >= Self.holdTime { state = .ignore; return [.fired(z)] }
        case .armed(let z, let start, _):
            if t.id != start.id { state = .ignore; return [.slideEnded] }
            let dx = abs(t.x - start.x), dy = abs(t.y - start.y)
            if dx > 0.06 { state = .ignore; return [.slideEnded] }
            else if dy > 0.015 { state = .sliding(z, t.id, t.y) }
        case .sliding(let z, let id, let origin):
            if t.id != id { state = .ignore; return [.slideEnded] }
            return [.slide(z, t.y - origin)]
        case .ignore: break
        }
        return []
    }
}
