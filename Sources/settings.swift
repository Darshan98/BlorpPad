import Cocoa

// a picture of the trackpad; click a zone to edit it
final class PadView: NSView {
    var config = Config.standard { didSet { needsDisplay = true } }
    var selected = Zone.topLeft { didSet { needsDisplay = true } }
    var pick: (Zone) -> Void = { _ in }
    override var isFlipped: Bool { true }

    func rect(_ z: Zone) -> NSRect {
        let w = bounds.width, h = bounds.height, cw = w * 0.27, ch = h * 0.22, ew = w * 0.13, mw = w * 0.34
        let r: NSRect
        switch z {
        case .topLeft: r = NSRect(x: 0, y: 0, width: cw, height: ch)
        case .topCentre: r = NSRect(x: (w - mw) / 2, y: 0, width: mw, height: ch)
        case .topRight: r = NSRect(x: w - cw, y: 0, width: cw, height: ch)
        case .bottomLeft: r = NSRect(x: 0, y: h - ch, width: cw, height: ch)
        case .bottomCentre: r = NSRect(x: (w - mw) / 2, y: h - ch, width: mw, height: ch)
        case .bottomRight: r = NSRect(x: w - cw, y: h - ch, width: cw, height: ch)
        case .leftEdge: r = NSRect(x: 0, y: ch, width: ew, height: h - ch * 2)
        case .rightEdge: r = NSRect(x: w - ew, y: ch, width: ew, height: h - ch * 2)
        }
        return r.insetBy(dx: 5, dy: 5)
    }
    override func draw(_ dirty: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 18, yRadius: 18).fill()
        let purple = NSColor(srgbRed: 0.45, green: 0.4, blue: 0.94, alpha: 1)
        for z in Zone.allCases {
            let s = config[z], on = config.enabled[z] != nil, r = rect(z)
            let path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
            purple.withAlphaComponent(z == selected ? 0.9 : on ? 0.28 : 0.07).setFill(); path.fill()
            if z == selected { purple.setStroke(); path.lineWidth = 3; path.stroke() }
            var text = on ? s.kind.title.replacingOccurrences(of: "…", with: "") : "+"
            if on && s.kind == .openApp, let p = s.app { text = "Open " + ((p as NSString).lastPathComponent as NSString).deletingPathExtension }
            if on && s.kind == .keys { text = s.keyLabel ?? "Keys" }
            let style = NSMutableParagraphStyle(); style.alignment = .center
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: on ? 11 : 16, weight: .medium), .paragraphStyle: style,
                .foregroundColor: z == selected ? NSColor.white : on ? NSColor.labelColor : NSColor.tertiaryLabelColor]
            NSGraphicsContext.saveGraphicsState()
            var area = r
            if z.isEdge {       // read the side labels sideways: up on the left, down on the right
                let turn = NSAffineTransform()
                turn.translateX(by: r.midX, yBy: r.midY); turn.rotate(byDegrees: z == .leftEdge ? -90 : 90); turn.concat()
                area = NSRect(x: -r.height / 2, y: -r.width / 2, width: r.height, height: r.width)
            }
            let box = area.insetBy(dx: 4, dy: 2), size = (text as NSString).boundingRect(with: box.size, options: .usesLineFragmentOrigin, attributes: a)
            (text as NSString).draw(with: NSRect(x: box.minX, y: box.midY - size.height / 2, width: box.width, height: size.height), options: .usesLineFragmentOrigin, attributes: a)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if let z = Zone.allCases.first(where: { rect($0).contains(p) }) { pick(z) }
    }
}

final class Settings: NSObject, NSWindowDelegate {
    var config: Config
    var changed: (Config) -> Void
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 520), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let pad = PadView(frame: NSRect(x: 30, y: 190, width: 420, height: 270))
    let heading = NSTextField(labelWithString: "")
    let hint = NSTextField(labelWithString: "")
    let triggers = NSSegmentedControl(labels: ["Double tap", "Triple tap", "Touch and hold"], trackingMode: .selectOne, target: nil, action: nil)
    let actions = NSPopUpButton()
    let extra = NSButton(title: "", target: nil, action: nil)
    var monitor: Any?

    init(_ config: Config, _ changed: @escaping (Config) -> Void) {
        self.config = config; self.changed = changed
        super.init()
        window.title = "BlorpPad Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let v = window.contentView!
        let title = NSTextField(labelWithString: "Click a part of the trackpad to change what it does.")
        title.frame = NSRect(x: 30, y: 478, width: 420, height: 20); title.alignment = .center; v.addSubview(title)
        heading.font = .boldSystemFont(ofSize: 14); heading.frame = NSRect(x: 30, y: 152, width: 420, height: 20)
        triggers.frame = NSRect(x: 28, y: 116, width: 424, height: 28)
        actions.frame = NSRect(x: 28, y: 80, width: 250, height: 28)
        extra.frame = NSRect(x: 284, y: 78, width: 170, height: 32); extra.bezelStyle = .rounded
        hint.font = .systemFont(ofSize: 11); hint.textColor = .secondaryLabelColor; hint.frame = NSRect(x: 30, y: 52, width: 420, height: 18)
        let reset = NSButton(title: "Reset to defaults", target: self, action: #selector(resetAll))
        reset.bezelStyle = .rounded; reset.frame = NSRect(x: 310, y: 12, width: 146, height: 32)
        triggers.target = self; triggers.action = #selector(pickTrigger)
        actions.target = self; actions.action = #selector(pickAction)
        extra.target = self; extra.action = #selector(configure)
        pad.pick = { [unowned self] z in stopRecording(); pad.selected = z; refresh() }
        for sub in [pad, heading, triggers, actions, extra, hint, reset] as [NSView] { v.addSubview(sub) }
        refresh()
    }
    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ n: Notification) { stopRecording() }
    func windowDidResignKey(_ n: Notification) { stopRecording(); refresh() }

    static let names: [Zone: String] = [.leftEdge: "Left edge", .rightEdge: "Right edge", .topLeft: "Top left corner", .topCentre: "Top middle",
        .topRight: "Top right corner", .bottomLeft: "Bottom left corner", .bottomCentre: "Bottom middle", .bottomRight: "Bottom right corner"]

    func refresh() {
        let z = pad.selected, s = config[z]
        pad.config = config
        heading.stringValue = Self.names[z]!
        actions.removeAllItems()
        let choices = Kind.choices(for: z)
        actions.addItems(withTitles: choices.map { $0.title })
        actions.selectItem(at: choices.firstIndex(of: s.kind) ?? 0)
        triggers.isHidden = z.isEdge
        triggers.selectedSegment = Trigger.allCases.firstIndex(of: s.trigger)!
        extra.isHidden = s.kind != .openApp && s.kind != .keys
        if s.kind == .openApp { extra.title = s.app.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? "Choose app…" }
        if s.kind == .keys { extra.title = monitor != nil ? "Type it now…" : s.keyLabel ?? "Record shortcut" }
        hint.stringValue = z.isEdge ? "Double tap, then slide up or down along the edge."
            : s.kind == .none ? "Nothing here, so this spot works like normal trackpad." : "Ordinary clicks are blocked in this spot."
    }
    func update(_ change: (inout Setting) -> Void) {
        var s = config[pad.selected]; change(&s); config[pad.selected] = s
        config.save(); changed(config); refresh()
    }
    @objc func pickTrigger() { update { $0.trigger = Trigger.allCases[triggers.selectedSegment] } }
    @objc func pickAction() {
        stopRecording()
        let kind = Kind.choices(for: pad.selected)[actions.indexOfSelectedItem]
        update { $0.kind = kind }
        if (kind == .openApp && config[pad.selected].app == nil) || (kind == .keys && config[pad.selected].keyCode == nil) { configure() }
    }
    @objc func resetAll() { stopRecording(); config = .standard; config.save(); changed(config); refresh() }
    @objc func configure() {
        if config[pad.selected].kind == .openApp {
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
            panel.beginSheetModal(for: window) { [unowned self] r in if r == .OK, let url = panel.url { update { $0.app = url.path } } }
        } else if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] e in
                record(e); return nil
            }
            refresh()
        } else { stopRecording(); refresh() }
    }
    func record(_ e: NSEvent) {
        let flags = e.modifierFlags.intersection([.command, .option, .control, .shift])
        stopRecording()
        if e.keyCode == 53 && flags.isEmpty { refresh(); return }   // Esc cancels
        let special: [UInt16: String] = [36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        var label = ""
        for (f, s) in [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")] where flags.contains(f) { label += s }
        label += special[e.keyCode] ?? (e.charactersIgnoringModifiers ?? "?").uppercased()
        var cg: CGEventFlags = []
        if flags.contains(.command) { cg.insert(.maskCommand) }
        if flags.contains(.option) { cg.insert(.maskAlternate) }
        if flags.contains(.control) { cg.insert(.maskControl) }
        if flags.contains(.shift) { cg.insert(.maskShift) }
        if (96...122).contains(Int(e.keyCode)) { cg.insert(.maskSecondaryFn) }
        update { $0.keyCode = e.keyCode; $0.modifiers = cg.rawValue; $0.keyLabel = label }
    }
    func stopRecording() { if let m = monitor { NSEvent.removeMonitor(m); monitor = nil } }
}
