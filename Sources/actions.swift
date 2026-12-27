import Cocoa

enum Kind: String, CaseIterable, Codable {
    case none, volume, brightness
    case previousDesktop, nextDesktop, missionControl, appWindows
    case playPause, nextTrack, previousTrack, mute
    case screenshot, lockScreen, openApp, keys

    var title: String {
        switch self {
        case .none: return "Nothing"
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .previousDesktop: return "Previous desktop"
        case .nextDesktop: return "Next desktop"
        case .missionControl: return "Mission Control"
        case .appWindows: return "Show this app's windows"
        case .playPause: return "Play / pause"
        case .nextTrack: return "Next track"
        case .previousTrack: return "Previous track"
        case .mute: return "Mute / unmute"
        case .screenshot: return "Screenshot a selection"
        case .lockScreen: return "Lock screen"
        case .openApp: return "Open an app…"
        case .keys: return "Press a keyboard shortcut…"
        }
    }
    static func choices(for zone: Zone) -> [Kind] {
        zone.isEdge ? [.none, .volume, .brightness] : allCases.filter { $0 != .volume && $0 != .brightness }
    }
}

struct Setting: Codable, Equatable {
    var kind: Kind = .none
    var trigger: Trigger = .doubleTap
    var app: String?                 // path, for openApp
    var keyCode: UInt16?             // for keys
    var modifiers: UInt64?
    var keyLabel: String?
}

struct Config: Codable, Equatable {
    var zones: [String: Setting]

    static let standard = Config(zones: [
        Zone.leftEdge.rawValue: Setting(kind: .brightness), Zone.rightEdge.rawValue: Setting(kind: .volume),
        Zone.topLeft.rawValue: Setting(kind: .previousDesktop), Zone.topRight.rawValue: Setting(kind: .nextDesktop),
        Zone.topCentre.rawValue: Setting(kind: .missionControl)])

    subscript(z: Zone) -> Setting {
        get { zones[z.rawValue] ?? Setting() }
        set { zones[z.rawValue] = newValue }
    }
    // only zones that would actually do something take over that part of the trackpad
    var enabled: [Zone: Trigger] {
        var out: [Zone: Trigger] = [:]
        for z in Zone.allCases {
            let s = self[z]
            if s.kind == .none || (s.kind == .openApp && s.app == nil) || (s.kind == .keys && s.keyCode == nil) { continue }
            out[z] = z.isEdge ? .doubleTap : s.trigger
        }
        return out
    }
    static func load() -> Config {
        guard let d = UserDefaults.standard.data(forKey: "config"), let c = try? JSONDecoder().decode(Config.self, from: d) else { return standard }
        return c
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "config") } }
}

func press(_ key: CGKeyCode, _ flags: CGEventFlags) {
    var flags = flags
    // arrows and function keys carry these flags on a real keyboard
    if (123...126).contains(Int(key)) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
    }
}
func mediaKey(_ key: Int) {
    for down in [true, false] {
        let state = down ? 0xA : 0xB
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                           windowNumber: 0, context: nil, subtype: 8, data1: (key << 16) | (state << 8), data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
    }
}
func runAction(_ s: Setting) {
    switch s.kind {
    case .none, .volume, .brightness: break
    case .previousDesktop: press(123, .maskControl)
    case .nextDesktop: press(124, .maskControl)
    case .appWindows: press(125, .maskControl)
    // same as swiping up with three fingers; doing it again closes it
    case .missionControl: NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"), configuration: NSWorkspace.OpenConfiguration())
    case .playPause: mediaKey(16)
    case .nextTrack: mediaKey(17)
    case .previousTrack: mediaKey(18)
    case .mute: mediaKey(7)
    case .screenshot: press(21, [.maskCommand, .maskShift])
    case .lockScreen: press(12, [.maskCommand, .maskControl])
    case .openApp: if let p = s.app { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: p), configuration: NSWorkspace.OpenConfiguration()) }
    case .keys: if let k = s.keyCode { press(k, CGEventFlags(rawValue: s.modifiers ?? 0)) }
    }
}
