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

    var resizeGuess: Int? { Resize.silhouette(samples, hot: hot, aspect: aspect) }

    func distance(to other: Self) -> Double {
        var pixels = 0
        for i in samples.indices { pixels += abs(Int(samples[i])-Int(other.samples[i])) }
        let offset = min(1, abs(hot.x-other.hot.x)+abs(hot.y-other.hot.y))
        let ratio = min(1, abs(log(aspect / other.aspect)))
        return Double(pixels) / Double(samples.count*255) + Double(offset)*0.15 + Double(ratio)*0.07
    }
}

// Keep the original diagonal in slot 11 and move in slot 12. Indices are zero-based.
enum Resize {
    static let downRight = 10, vertical = 12, horizontal = 13, upRight = 14
    static let slots = [downRight, vertical, horizontal, upRight]

    // Quartz uses a top-left origin with y increasing downwards.
    static func edge(at point: CGPoint, in frame: CGRect, margin: CGFloat = 7) -> Int? {
        guard frame.width > 50, frame.height > 38,
              frame.insetBy(dx: -margin, dy: -margin).contains(point) else { return nil }
        let dx = min(abs(point.x-frame.minX), abs(point.x-frame.maxX))
        let dy = min(abs(point.y-frame.minY), abs(point.y-frame.maxY))
        guard min(dx,dy) <= margin else { return nil }
        if max(dx,dy) <= 15 {
            return (point.x < frame.midX) == (point.y < frame.midY) ? downRight : upRight
        }
        return dx < dy ? horizontal : vertical
    }

    // Fallback for custom resize arrows: check the hot spot, orientation and two flared tips.
    static func silhouette(_ samples: [UInt8], hot: CGPoint, aspect: CGFloat) -> Int? {
        guard abs(hot.x-0.5) < 0.23, abs(hot.y-0.5) < 0.23 else { return nil }
        var xx = 0, yy = 0, xy = 0, middle = 0, start = 0, end = 0, centerLine = 0
        for row in 0..<20 {
            for col in 0..<20 where samples[(row*20+col)*2] >= 142 {
                let x = 2*col-19, y = 2*row-19
                xx += x*x; yy += y*y; xy += x*y
                let (across,along) = aspect < 1 ? (x,y) : (y,x)
                if abs(along) < 6 { middle += 1 }
                if (-17 ... -7).contains(along) { start += 1 }
                if (7...17).contains(along) { end += 1 }
                if abs(across) <= 5 { centerLine += 1 }
            }
        }
        if (0.68...1.47).contains(aspect), xx > 1000, yy > 1000,
           abs(Double(xy)) > 0.58 * sqrt(Double(xx) * Double(yy)) {
            return xy > 0 ? downRight : upRight
        }
        if (aspect < 0.66 || aspect > 1.52), max(aspect,1/aspect) < 3.8,
           centerLine >= 40, middle > 8, min(start,end) > middle + 10 {
            return aspect < 1 ? vertical : horizontal
        }
        return nil
    }
}

// If the window manager supplies no cursor, use only the foreground application's visible
// rectangles. No screen pixels, window titles, or event taps. Discard the cache on app change.
@MainActor private final class WindowBorders {
    private var cached: [CGRect] = []
    private var owner: pid_t = 0
    private var nextRefresh = 0.0
    func reset() { owner = 0; cached = []; nextRefresh = 0 }
    func slot(at mouse: CGPoint, time: Double, margin: CGFloat) -> Int? {
        guard let first = NSScreen.screens.first,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        if owner != pid || time >= nextRefresh {
            owner = pid
            nextRefresh = time + 0.20
            cached.removeAll(keepingCapacity: true)
            let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
            if let rows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
                for row in rows {
                    guard (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                          (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                          let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                          let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                          rect.width > 50, rect.height > 38 else { continue }
                    cached.append(rect)
                }
            }
        }
        let point = CGPoint(x: mouse.x, y: first.frame.maxY-mouse.y)
        for rect in cached {
            if let slot = Resize.edge(at: point, in: rect, margin: margin) { return slot }
            if rect.contains(point) { break }
        }
        return nil
    }
}

struct ResizeDrag {
    private var held: Int?
    private var last: Int?
    private var seen = 0.0
    private var pressed = false
    mutating func resolve(_ candidate: Int?, down: Bool, time: Double) -> Int? {
        defer { pressed = down }
        if !down { held = nil }
        if let held = held { return held }
        if let slot = candidate, Resize.slots.contains(slot) {
            last = slot; seen = time
            if down { held = slot }
            return slot
        }
        // Some window servers switch to an arrow, or nil, between mouse-down and resizing.
        if (candidate == nil || candidate == 0), down, !pressed, time-seen < 0.16, let last = last {
            held = last
            return last
        }
        if candidate == nil, time-seen < 0.16 { return last }
        last = nil
        return candidate
    }
}

@MainActor final class PointerReader {
    private static func diagonal(_ downRight: Bool) -> NSCursor {
        if #available(macOS 15.0, *) {
            return NSCursor.frameResize(position: downRight ? .bottomRight : .topRight, directions: .all)
        }
        // Pre-15 AppKit has no public diagonal cursor. This fallback stays inside the trial view.
        let image = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { _ in
            let arrow = NSBezierPath()
            let points = [(3,3),(11,3),(8,6),(18,16),(21,13),(21,21),(13,21),(16,18),(6,8),(3,11)]
            for (index,point) in points.enumerated() {
                let p = NSPoint(x: CGFloat(point.0), y: CGFloat(downRight ? 24-point.1 : point.1))
                if index == 0 { arrow.move(to: p) } else { arrow.line(to: p) }
            }
            arrow.close(); arrow.lineJoinStyle = .round; arrow.lineWidth = 2.5
            NSColor.white.setStroke(); arrow.stroke(); NSColor.black.setFill(); arrow.fill()
            return true
        }
        return NSCursor(image: image, hotSpot: CGPoint(x: 12, y: 12))
    }
    static let standards: [NSCursor] = [
        .arrow, .iBeam, .pointingHand, .openHand, .operationNotAllowed, .contextualMenu,
        .dragCopy, .crosshair, .iBeamCursorForVerticalLayout, .dragLink, diagonal(true), .closedHand,
        .resizeUpDown, .resizeLeftRight, diagonal(false)
    ]
    static var resizeVariants: [(Int, NSCursor)] {
        var variants: [(Int, NSCursor)] = [
            (Resize.vertical, .resizeUpDown), (Resize.vertical, .resizeUp), (Resize.vertical, .resizeDown),
            (Resize.horizontal, .resizeLeftRight), (Resize.horizontal, .resizeLeft), (Resize.horizontal, .resizeRight)
        ]
        if #available(macOS 15.0, *) {
            variants.append((Resize.vertical, .rowResize))
            variants.append((Resize.horizontal, .columnResize))
            let positions: [(Int, NSCursor.FrameResizePosition)] = [
                (Resize.vertical, .top), (Resize.vertical, .bottom), (Resize.horizontal, .left), (Resize.horizontal, .right),
                (Resize.downRight, .topLeft), (Resize.downRight, .bottomRight),
                (Resize.upRight, .topRight), (Resize.upRight, .bottomLeft)
            ]
            let directions: [NSCursor.FrameResizeDirection.Set] = [.all, .inward, .outward]
            for (slot,position) in positions {
                for direction in directions {
                    variants.append((slot, .frameResize(position: position, directions: direction)))
                }
            }
        }
        return variants
    }
    private var borders = WindowBorders()
    private var drag = ResizeDrag()
    func reset() { borders.reset(); drag = ResizeDrag() }

    private var known: [(Int, CursorShape)] = []
    private var markerCursors: [String:NSCursor] = [:]
    private let store: MovieStore
    init(_ store: MovieStore) {
        self.store = store
        for (i,cursor) in Self.standards.enumerated() { register(cursor, for: i) }
        for (slot,cursor) in Self.resizeVariants { register(cursor, for: slot) }
    }
    private func register(_ cursor: NSCursor, for slot: Int) {
        if let shape = CursorShape(cursor), !known.contains(where: { $0.0 == slot && $0.1.distance(to: shape) == 0 }) {
            known.append((slot,shape))
        }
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
            if distance == 0 { return id }
            if distance < limit { best = id; limit = distance }
        }
        if limit < 0.09 { return best }
        return shape.resizeGuess ?? best
    }
    func activeSlot(mouse: CGPoint, time: Double) -> Int? {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        var slot = recognize(NSCursor.currentSystem)
        if slot == nil || (slot == 0 && down) {
            slot = borders.slot(at: mouse, time: time, margin: slot == nil ? 8 : 3) ?? slot
        }
        return drag.resolve(slot, down: down, time: time)
    }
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
    @objc private func suspend() { sleeping = true; reader.reset(); hide(); ticker?.invalidate(); ticker = nil }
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
        reader.reset()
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
            let found = pinned ?? reader.activeSlot(mouse: mouse, time: now)
            if found != current { current = found; statusChanged?(current) }
            nextSample = now + (moving ? 0.045 : 0.14)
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
