import Cocoa
import CoreAudio
import ServiceManagement

func log(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

// MARK: volume
func outputDevice() -> AudioObjectID {
    var id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
    var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
    return id
}
func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
}
let virtualMainVolume: AudioObjectPropertySelector = 0x766d7663 // 'vmvc'
func getVolume() -> Float? {
    var v = Float32(0), size = UInt32(4), a = address(virtualMainVolume)
    return AudioObjectGetPropertyData(outputDevice(), &a, 0, nil, &size, &v) == noErr ? v : nil
}
func setVolume(_ value: Float) {
    var v = value, a = address(virtualMainVolume)
    AudioObjectSetPropertyData(outputDevice(), &a, 0, nil, 4, &v)
    var mute: UInt32 = value <= 0 ? 1 : 0, m = address(kAudioDevicePropertyMute)
    AudioObjectSetPropertyData(outputDevice(), &m, 0, nil, 4, &mute)
}

// MARK: brightness (private DisplayServices, built-in screen)
let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
func builtInDisplay() -> CGDirectDisplayID {
    var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
    CGGetOnlineDisplayList(8, &ids, &n)
    return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
}
func getBrightness() -> Float? {
    typealias F = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    guard let p = dlsym(displayServices, "DisplayServicesGetBrightness") else { return nil }
    var v: Float = 0
    return unsafeBitCast(p, to: F.self)(builtInDisplay(), &v) == 0 ? v : nil
}
func setBrightness(_ v: Float) {
    typealias F = @convention(c) (CGDirectDisplayID, Float) -> Int32
    guard let p = dlsym(displayServices, "DisplayServicesSetBrightness") else { return }
    _ = unsafeBitCast(p, to: F.self)(builtInDisplay(), v)
}

// MARK: app
final class App: NSObject, NSApplicationDelegate {
    var config = Config.load()
    lazy var recogniser = Recogniser(config.enabled)
    var settings: Settings?
    let hud = HUD()
    var item: NSStatusItem!
    var paused = false
    var tap: CFMachPort?
    var anchor: CGPoint?        // pointer position when a touch started
    var pressed = false        // we dropped a mouse down, so drop its mouse up too
    var touchClock = 0.0       // time of the latest touch frame
    var clockRead = Date()
    var startLevel: Float = 0
    var step = -1
    
    var lastFrame = Date.distantPast

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.and.hand.point.up.left", accessibilityDescription: "Blorp Pad")
        let menu = NSMenu()
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","); prefs.target = self; menu.addItem(prefs)
        for (title, action) in [("Pause gestures", #selector(togglePause(_:))), ("Quit Blorp Pad", #selector(quit))] {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self; menu.addItem(i)
        }
        let login = NSMenuItem(title: "Start at login", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.insertItem(login, at: 2)
        item.menu = menu
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        installTap()
        log("trackpads: \(Multitouch.start())")
    }

    @objc func openSettings() {
        if settings == nil {
            settings = Settings(config) { [unowned self] c in config = c; recogniser = Recogniser(c.enabled) }
        }
        settings?.show()
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func toggleLogin(_ i: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { log("start at login failed: \(error.localizedDescription)") }
        i.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
    @objc func togglePause(_ i: NSMenuItem) {
        paused.toggle()
        i.title = paused ? "Resume gestures" : "Pause gestures"
        item.button?.appearsDisabled = paused
        recogniser = Recogniser(config.enabled)
    }

    // drops the clicks that tap-to-click makes from our double taps, and holds the pointer still during a slide
    func installTap() {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, info in
            let app = Unmanaged<App>.fromOpaque(info!).takeUnretainedValue()
            return app.filter(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else {
            // no Accessibility permission yet: try again shortly
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.installTap() }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        log("accessibility granted, pointer control on")
    }

    func filter(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // never stay frozen if touch frames stop arriving
        if recogniser.active && Date().timeIntervalSince(lastFrame) > 0.5 { recogniser = Recogniser(config.enabled) }
        switch type {
        case .leftMouseDown:
            if paused { return false }
            let now = touchClock + Date().timeIntervalSince(clockRead)
            pressed = recogniser.active || now < recogniser.swallowClicksUntil
            return pressed
        case .leftMouseUp:
            defer { pressed = false }
            return pressed
        default:
            guard recogniser.active, let anchor else { return false }
            CGWarpMouseCursorPosition(anchor)
            return true
        }
    }

    func frame(_ touches: [Touch], at time: Double) {
        if paused { return }
        lastFrame = Date(); touchClock = time; clockRead = lastFrame
        handle(recogniser.update(touches, at: time))
    }

    func handle(_ events: [Event]) {
        for event in events {
            switch event {
            case .slideBegan(let zone):
                let bright = config[zone].kind == .brightness
                anchor = CGEvent(source: nil)?.location
                startLevel = (bright ? getBrightness() : getVolume()) ?? 0.5
                step = -1
                hud.show(startLevel, brightness: bright)
                log("slide \(zone)")
            case .slide(let zone, let delta):
                let bright = config[zone].kind == .brightness
                let level = min(1, max(0, startLevel + Float(delta) * 1.4))
                if bright { setBrightness(level) } else { setVolume(level) }
                hud.show(level, brightness: bright)
                let s = Int(level * 16)
                if s != step { step = s; NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            case .slideEnded:
                break
            case .fired(let zone):
                log("\(zone): \(config[zone].kind)")
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                runAction(config[zone])
            }
        }
    }
}

// MARK: raw finger positions (private MultitouchSupport)
typealias ContactCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
let delegate = App()

let contact: ContactCallback = { _, data, count, time, _ in
    var touches: [Touch] = []
    if let data {
        for i in 0..<Int(count) {
            let p = data + i * 96   // size of one contact record
            let state = p.load(fromByteOffset: 20, as: Int32.self)
            if state == 3 || state == 4 {   // finger down on the glass
                touches.append(Touch(id: p.load(fromByteOffset: 16, as: Int32.self),
                                     x: Double(p.load(fromByteOffset: 32, as: Float.self)),
                                     y: Double(p.load(fromByteOffset: 36, as: Float.self))))
            }
        }
    }
    DispatchQueue.main.async { delegate.frame(touches, at: time) }
    return 0
}

enum Multitouch {
    static var devices: CFArray?
    static let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    static func list() -> CFArray? {
        typealias Create = @convention(c) () -> Unmanaged<CFMutableArray>?
        guard let p = dlsym(lib, "MTDeviceCreateList") else { return nil }
        return unsafeBitCast(p, to: Create.self)()?.takeRetainedValue()
    }
    static func start() -> Int {
        typealias Register = @convention(c) (UnsafeMutableRawPointer, ContactCallback) -> Void
        typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
        devices = list()
        guard let devices, let r = dlsym(lib, "MTRegisterContactFrameCallback"), let s = dlsym(lib, "MTDeviceStart") else { return 0 }
        for i in 0..<CFArrayGetCount(devices) {
            let d = UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(devices, i)!)
            unsafeBitCast(r, to: Register.self)(d, contact)
            _ = unsafeBitCast(s, to: Start.self)(d, 0)
        }
        return CFArrayGetCount(devices)
    }
}

if let i = CommandLine.arguments.firstIndex(of: "--render") {
    // contact sheet of both scenes, for checking the drawings
    let levels: [CGFloat] = [0, 0.25, 0.5, 0.75, 0.9, 1]
    let sheet = NSImage(size: NSSize(width: 620, height: 660), flipped: true) { _ in
        NSColor.gray.setFill(); NSRect(x: 0, y: 0, width: 620, height: 660).fill()
        for (col, bright) in [true, false].enumerated() {
            for (row, level) in levels.enumerated() {
                let v = HUDView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
                v.level = level; v.brightness = bright; v.clock = 1.3; v.shatter = level > 0.92 ? 0.7 : 0
                NSGraphicsContext.saveGraphicsState()
                let move = NSAffineTransform(); move.translateX(by: CGFloat(col) * 310 + 5, yBy: CGFloat(row) * 110 + 5); move.concat()
                v.draw(v.bounds)
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        return true
    }
    let rep = NSBitmapImageRep(data: sheet.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1] + "/hud.png"))
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--render-settings") {
    let app = NSApplication.shared
    app.appearance = NSAppearance(named: .aqua)
    var c = Config.standard
    c[.bottomLeft] = Setting(kind: .playPause, trigger: .tripleTap)
    c[.bottomRight] = Setting(kind: .openApp, trigger: .hold, app: "/System/Applications/Notes.app")
    let s = Settings(c) { _ in }
    s.pad.selected = .bottomRight; s.refresh()
    let v = s.window.contentView!
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1] + "/settings.png"))
    exit(0)
}

if CommandLine.arguments.contains("--selftest") {
    var failures = 0
    var zones = Config.standard.enabled
    // each step is one frame, 0.05s apart; an empty frame means all fingers lifted
    func run(_ name: String, _ frames: [[Touch]], _ expect: (([Event]) -> Bool)) {
        var r = Recogniser(zones), out: [Event] = []
        for (i, f) in frames.enumerated() { out += r.update(f, at: Double(i) * 0.05) }
        let ok = expect(out); if !ok { failures += 1 }
        print(ok ? "ok  " : "FAIL", name)
    }
    func t(_ x: Double, _ y: Double, _ id: Int32 = 1) -> Touch { Touch(id: id, x: x, y: y) }
    let right = t(0.97, 0.3), left = t(0.02, 0.6, 2), corner = t(0.95, 0.93)
    run("double tap right and slide", [[right], [], [right], [t(0.97, 0.36)], [t(0.97, 0.5)], []]) { $0.first == .slideBegan(.rightEdge) && $0.contains { if case .slide = $0 { return true }; return false } && $0.last == .slideEnded }
    run("double tap left and slide", [[left], [], [left], [t(0.02, 0.5, 2)], [t(0.02, 0.3, 2)], []]) { $0.first == .slideBegan(.leftEdge) }
    run("single slide does nothing", [[right], [t(0.97, 0.6)], []]) { $0.isEmpty }
    run("single corner tap does nothing", [[corner], []]) { $0.isEmpty }
    run("double tap top right", [[corner], [], [corner], []]) { $0 == [.fired(.topRight)] }
    run("double tap top left", [[t(0.05, 0.93)], [], [t(0.05, 0.93)], []]) { $0 == [.fired(.topLeft)] }
    run("taps too far apart do nothing", [[corner]] + Array(repeating: [], count: 10) + [[corner], []]) { $0.isEmpty }
    run("two different corners do nothing", [[corner], [], [t(0.05, 0.93)], []]) { $0.isEmpty }
    run("double tap top centre", [[t(0.5, 0.94)], [], [t(0.5, 0.94)], []]) { $0 == [.fired(.topCentre)] }
    run("single tap top centre does nothing", [[t(0.5, 0.94)], []]) { $0.isEmpty }
    run("middle double tap does nothing", [[t(0.5, 0.5)], [], [t(0.5, 0.5)], []]) { $0.isEmpty }
    run("two fingers are ignored", [[right, t(0.9, 0.3, 2)], [], [right, t(0.9, 0.3, 2)], []]) { $0.isEmpty }
    let low = t(0.05, 0.08)
    run("switched-off bottom corner does nothing on double tap", [[low], [], [low], [t(0.05, 0.08)], []]) { !$0.contains(.fired(.bottomLeft)) }
    run("switched-off bottom corner still belongs to the edge", [[low], [], [low], [t(0.05, 0.2)], [t(0.05, 0.4)], []]) { $0.first == .slideBegan(.leftEdge) }
    zones[.bottomLeft] = .tripleTap; zones[.bottomRight] = .hold
    run("triple tap fires on the third", [[low], [], [low], [], [low], []]) { $0 == [.fired(.bottomLeft)] }
    run("two taps are not a triple", [[low], [], [low], []]) { $0.isEmpty }
    let held = t(0.95, 0.08)
    run("touch and hold fires once", Array(repeating: [held], count: 30) + [[]]) { $0 == [.fired(.bottomRight)] }
    run("a short touch is not a hold", [[held], [held], []]) { $0.isEmpty }
    run("a moving finger is not a hold", [[held]] + Array(repeating: [t(0.85, 0.1)], count: 30) + [[]]) { $0.isEmpty }
    run("double tap does not fire a hold zone", [[held], [], [held], []]) { $0.isEmpty }
    var saved = Config.standard; saved[.bottomCentre] = Setting(kind: .keys)
    let round = try? JSONDecoder().decode(Config.self, from: JSONEncoder().encode(saved))
    let unset = saved.enabled[.bottomCentre] == nil
    print(round == saved ? "ok  " : "FAIL", "settings survive saving"); if round != saved { failures += 1 }
    print(unset ? "ok  " : "FAIL", "a shortcut with no keys stays switched off"); if !unset { failures += 1 }
    zones = Config.standard.enabled
    func clicksDropped(_ name: String, _ frames: [[Touch]], at now: Double, _ expect: Bool) {
        var r = Recogniser(zones)
        for (i, f) in frames.enumerated() { _ = r.update(f, at: Double(i) * 0.05) }
        let ok = (now < r.swallowClicksUntil) == expect; if !ok { failures += 1 }
        print(ok ? "ok  " : "FAIL", name)
    }
    clicksDropped("press held at right edge is dropped", [[right], [right]], at: 0.06, true)
    clicksDropped("tap click after leaving a corner is dropped", [[corner], []], at: 0.15, true)
    clicksDropped("click in a switched-off spot works", [[t(0.5, 0.05)]], at: 0.01, false)
    clicksDropped("click in the middle works", [[t(0.5, 0.5)]], at: 0.01, false)
    clicksDropped("edge is forgotten after a moment", [[right], []], at: 1.0, false)
    print("volume", getVolume() as Any, "brightness", getBrightness() as Any)
    print("trackpads", Multitouch.list().map { CFArrayGetCount($0) } ?? 0)
    exit(failures == 0 ? 0 : 1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
