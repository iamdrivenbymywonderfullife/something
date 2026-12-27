import AppKit
import CoreGraphics

// Compare just the pointer images supplied by AppKit. No reading the screen or logging input.
struct CursorShape {
    private let samples: [UInt8]
    private let hot: CGPoint
    private let aspect: CGFloat

    @MainActor init?(_ cursor: NSCursor) {
        let image = cursor.image
        var area = CGRect(origin: .zero, size: image.size)
        guard area.width > 0, area.height > 0,
              let cg = image.cgImage(forProposedRect: &area, context: nil, hints: nil) else { return nil }
        let n = 40
        var rgba = [UInt8](repeating: 0, count: n * n * 4)
        let rendered = rgba.withUnsafeMutableBytes { buffer -> Bool in
            let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let ctx = CGContext(data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                      bytesPerRow: n*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: flags) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard rendered else { return nil }
        var l = n, b = n, r = 0, t = 0
        for y in 0..<n {
            for x in 0..<n where rgba[(y*n+x)*4+3] >= 55 {
                l = min(x,l); b = min(y,b); r = max(x,r); t = max(y,t)
            }
        }
        guard r >= l, t >= b else { return nil }
        let w = r-l+1, h = t-b+1
        var sample = [UInt8]()
        sample.reserveCapacity(20*20*2)
        for y in 0..<20 {
            let sy = b + (2*y+1)*h/40
            for x in 0..<20 {
                let sx = l + (2*x+1)*w/40
                let i = 4*(sy*n+sx)
                sample.append(rgba[i+3])
                sample.append(UInt8((Int(rgba[i])+Int(rgba[i+1])+Int(rgba[i+2]))/3))
            }
        }
        samples = sample
        let hx = cursor.hotSpot.x * CGFloat(n) / image.size.width
        let hy = cursor.hotSpot.y * CGFloat(n) / image.size.height
        hot = CGPoint(x: (hx-CGFloat(l))/CGFloat(w), y: (hy-CGFloat(b))/CGFloat(h))
        aspect = (CGFloat(w)*image.size.width)/(CGFloat(h)*image.size.height)
    }

    func distance(to other: Self) -> Double {
        var pixels = 0
        for i in samples.indices { pixels += abs(Int(samples[i])-Int(other.samples[i])) }
        let offset = min(1, abs(hot.x-other.hot.x)+abs(hot.y-other.hot.y))
        let ratio = min(1, abs(log(aspect / other.aspect)))
        return Double(pixels) / Double(samples.count*255) + Double(offset)*0.15 + Double(ratio)*0.07
    }
}

@MainActor final class PointerReader {
    static var standards: [NSCursor] {
        [.arrow, .iBeam, .pointingHand, .openHand, .operationNotAllowed, .contextualMenu,
         .dragCopy, .crosshair, .iBeamCursorForVerticalLayout, .dragLink, .resizeLeftRight, .closedHand]
    }
    private var known: [(Int, CursorShape)] = []
    private var markerCursors: [String:NSCursor] = [:]
    private let store: MovieStore
    init(_ store: MovieStore) {
        self.store = store
        for (i,cursor) in Self.standards.enumerated() { register(cursor, for: i) }
        let extra: [NSCursor] = [.resizeUpDown, .resizeRight, .resizeLeft, .resizeUp, .resizeDown]
        for cursor in extra { register(cursor, for: 10) }
    }
    private func register(_ cursor: NSCursor, for slot: Int) {
        if let shape = CursorShape(cursor) { known.append((slot,shape)) }
    }
    func preview(_ plan: Plan, slot: Int) -> NSCursor {
        guard plan.style != "bear", plan.picks[slot] != "-" else { return Self.standards[slot] }
        let key = "\(plan.style)/\(slot)"
        if let cursor = markerCursors[key] { return cursor }
        guard let image = store.mark(plan.style, slot), let step = store.library.books["lulu"]?.steps[slot] else {
            return Self.standards[slot]
        }
        let cursor = NSCursor(image: image, hotSpot: NSPoint(x: step.hot[0], y: step.hot[1]))
        markerCursors[key] = cursor
        register(cursor, for: slot)
        return cursor
    }
    func recognize(_ cursor: NSCursor?) -> Int? {
        guard let cursor = cursor, let shape = CursorShape(cursor) else { return nil }
        var best: Int?, limit = 0.147
        for (id,template) in known {
            let distance = shape.distance(to: template)
            if distance < limit { best = id; limit = distance }
        }
        return best
    }
    func activeSlot() -> Int? { recognize(NSCursor.currentSystem) }
}

// Place the entire sticker on the display containing the hot spot, including displays with negative origins.
enum Tracking {
    static func origin(_ p: CGPoint, side: CGFloat, in rect: CGRect) -> CGPoint {
        let gap: CGFloat = 13
        let x = p.x + gap + side <= rect.maxX ? p.x + gap : p.x - gap - side
        let y = p.y - gap - side >= rect.minY ? p.y - gap - side : p.y + gap
        return CGPoint(x: max(rect.minX,min(rect.maxX-side,x)).rounded(),
                       y: max(rect.minY,min(rect.maxY-side,y)).rounded())
    }
}

final class Decoration: NSView {
    private let avatar = AnimatedView(frame: .zero)
    private let mark = NSImageView(frame: .zero)
    private(set) var shown = ""
    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(avatar)
        mark.imageScaling = .scaleProportionallyUpOrDown
        addSubview(mark)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        let edge = min(25, bounds.width * 0.27)
        let padding: CGFloat = mark.image == nil ? 0 : edge * 0.30
        avatar.frame = NSRect(x: padding, y: 0, width: bounds.width-padding, height: bounds.height-padding)
        mark.frame = NSRect(x: 0, y: bounds.height-edge, width: edge, height: edge)
    }
    func update(_ plan: Plan, slot: Int, store: MovieStore, withMark: Bool) {
        let id = plan.picks[slot]
        let key = "\(plan.style)/\(slot)/\(id)/\(withMark)"
        guard shown != key else { return }
        shown = key
        mark.image = withMark && id != "-" ? store.mark(plan.style, slot) : nil
        avatar.display(id, using: store)
        needsLayout = true
    }
    func clear() { shown = ""; avatar.clear(); mark.image = nil }
    var hasImage: Bool { avatar.hasImage }
    func refreshPlayback() { avatar.updatePlayback() }
}

final class PointerPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(decoration: Decoration) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 95, height: 95),
                   styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isMovable = false
        hidesOnDeactivate = false
        canHide = false
        level = .popUpMenu
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        contentView = decoration
    }
}

@MainActor final class Follower: NSObject {
    let art = Decoration(frame: .zero)
    lazy var panel = PointerPanel(decoration: art)
    let store: MovieStore
    let reader: PointerReader
    var previewIsActive = false
    var expired: (() -> Void)?
    var statusChanged: ((Int?) -> Void)?
    private(set) var plan: Plan?
    private(set) var pinned: Int?
    private(set) var current: Int?
    private var ticker: Timer?
    private var expireTimer: Timer?
    private var nextSample = 0.0
    private var point: CGPoint?
    private var lastFrame = CGRect.zero
    private var until: Date?
    private var visible = false
    private var sleeping = false
    private var lastActive: Double = 0
    private var lastInterval: TimeInterval = 0
    var active: Bool { plan != nil }
    var remaining: Int? { until.map { max(0, Int(ceil($0.timeIntervalSinceNow))) } }

    init(store: MovieStore, reader: PointerReader) {
        self.store = store
        self.reader = reader
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(suspend), name: name, object: nil)
        }
        for name in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(resume), name: name, object: nil)
        }
    }
    @objc private func suspend() { sleeping = true; hide(); ticker?.invalidate(); ticker = nil }
    @objc private func resume() {
        sleeping = false
        guard active else { return }
        if let end = until, end <= Date() { timeUp(); return }
        nextSample = 0
        schedule(1/60)
    }
    private func schedule(_ interval: TimeInterval) {
        if ticker != nil && lastInterval == interval { return }
        ticker?.invalidate()
        lastInterval = interval
        let timer = Timer(timeInterval: interval, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = interval * 0.15
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }
    func start(_ plan: Plan, fixedSlot: Int?, duration: TimeInterval?) {
        stop()
        guard store.library.books[plan.role]?.accepts(plan) == true, plan.count > 0 else { return }
        if let fixed = fixedSlot, (!plan.picks.indices.contains(fixed) || plan.picks[fixed] == "-") { return }
        self.plan = plan
        pinned = fixedSlot
        if let seconds = duration {
            until = Date().addingTimeInterval(seconds)
            let timer = Timer(fireAt: Date().addingTimeInterval(seconds), interval: 0, target: self, selector: #selector(timeUp), userInfo: nil, repeats: false)
            RunLoop.main.add(timer, forMode: .common)
            expireTimer = timer
        }
        nextSample = 0
        lastActive = ProcessInfo.processInfo.systemUptime
        schedule(1/60)
        tick()
    }
    private func hide() { if visible { panel.orderOut(nil); art.refreshPlayback(); visible = false } }
    @objc private func timeUp() { guard active else { return }; stop(); expired?() }
    func stop() {
        ticker?.invalidate(); ticker = nil
        expireTimer?.invalidate(); expireTimer = nil
        hide()
        plan = nil; pinned = nil; until = nil; current = nil; point = nil
        lastFrame = .zero
        art.clear()
    }
    @objc private func tick() {
        guard let plan = plan else { return }
        if let end = until, end <= Date() { timeUp(); return }
        guard !sleeping, !previewIsActive else { hide(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let mouse = NSEvent.mouseLocation
        if mouse != point { point = mouse; lastActive = now }
        let moving = now - lastActive < 0.45
        schedule(moving ? 1/60 : 1/24)
        if now >= nextSample {
            let found = pinned ?? reader.activeSlot()
            if found != current { current = found; statusChanged?(current) }
            nextSample = now + (moving ? 0.065 : 0.20)
        }
        guard let slot = current, plan.picks[slot] != "-",
              let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else { hide(); return }
        let side = CGFloat(plan.size)
        let origin = Tracking.origin(mouse, side: side, in: screen.frame)
        let frame = CGRect(origin: origin, size: CGSize(width: side, height: side))
        art.update(plan, slot: slot, store: store, withMark: true)
        if frame != lastFrame { panel.setFrame(frame, display: false); lastFrame = frame }
        if !visible { panel.orderFrontRegardless(); art.refreshPlayback(); visible = true }
    }
}
