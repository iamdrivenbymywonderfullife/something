import AppKit
import SwiftUI

// Previewing uses normal AppKit cursor rectangles inside this view only.
final class StageView: NSView {
    private let sprite = Decoration(frame: .zero)
    private let marker = NSImageView(frame: .zero)
    private var cursor: NSCursor = .arrow
    private var area: NSTrackingArea?
    private var position: NSPoint?
    private var hit: String?
    private var side: CGFloat = 95
    private var hasSticker = true
    private weak var follower: Follower?
    private var background = 0
    private var appearanceKey = ""
    private var lastLayout = NSSize.zero
    private var target: NSPoint { NSPoint(x: bounds.midX.rounded(), y: (bounds.midY+8).rounded()) }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = 13
        addSubview(sprite)
        marker.imageScaling = .scaleProportionallyUpOrDown
        addSubview(marker)
        setAccessibilityLabel("移动鼠标试用，在红色圆心单击以校准点击位置")
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        return self
    }
    func configure(_ p: Plan, index: Int, bg: Int, follower: Follower) {
        self.follower = follower
        let key = "\(p.picks[index]):\(index):\(p.size):\(p.style):\(bg)"
        guard key != appearanceKey else { return }
        appearanceKey = key
        background = bg
        side = CGFloat(p.size)
        hasSticker = p.picks[index] != "-"
        cursor = follower.reader.preview(p, slot: index)
        sprite.update(p, slot: index, store: follower.store, withMark: false)
        marker.image = cursor.image
        hit = nil
        window?.invalidateCursorRects(for: self)
        if position != nil { cursor.set() }
        arrange()
    }
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: cursor) }
    override func cursorUpdate(with event: NSEvent) { cursor.set() }
    override func updateTrackingAreas() {
        if let area = area { removeTrackingArea(area) }
        let region = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .cursorUpdate,
                                                          .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag],
                                    owner: self, userInfo: nil)
        area = region
        addTrackingArea(region)
        super.updateTrackingAreas()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let window = window {
            window.acceptsMouseMovedEvents = true
            NotificationCenter.default.addObserver(self, selector: #selector(leave), name: NSWindow.didResignKeyNotification, object: window)
        } else { leave() }
    }
    override func layout() {
        super.layout()
        if lastLayout != bounds.size { lastLayout = bounds.size; arrange() }
    }
    private func arrange() {
        let hero = min(212, min(bounds.width - 42, bounds.height - 46))
        let large = max(side,hero)
        let center = target
        sprite.isHidden = !hasSticker
        if let mouse = position {
            let size = min(side, max(1,min(bounds.width,bounds.height) - 14))
            let start = Tracking.origin(mouse, side: size, in: bounds.insetBy(dx: 3, dy: 3))
            sprite.frame = NSRect(origin: start, size: NSSize(width: size, height: size))
            marker.isHidden = true
        } else {
            sprite.frame = NSRect(x: center.x - large/2 + 5, y: center.y - large/2, width: large, height: large)
            marker.isHidden = false
            let length: CGFloat = hasSticker ? 40 : 72
            marker.frame = NSRect(x: hasSticker ? max(9,center.x - large*0.6) : center.x-length/2,
                                  y: hasSticker ? center.y + large*0.25 : center.y-length/2, width: length, height: length)
        }
        needsDisplay = true
    }
    private func move(_ event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        guard bounds.contains(loc) else { leave(); return }
        position = loc
        follower?.previewIsActive = true
        arrange()
    }
    @objc func leave() {
        position = nil
        hit = nil
        follower?.previewIsActive = false
        arrange()
    }
    override func mouseEntered(with event: NSEvent) { cursor.set(); move(event) }
    override func mouseExited(with event: NSEvent) { leave() }
    override func mouseMoved(with event: NSEvent) { move(event) }
    override func mouseDragged(with event: NSEvent) { move(event) }
    override func mouseDown(with event: NSEvent) {
        move(event)
        guard let point = position else { return }
        let d = Int(hypot(target.x-point.x,target.y-point.y).rounded())
        hit = d <= 9 ? "命中圆心  ·  偏差 \(d) pt" : "距圆心 \(d) pt，再试一次"
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let dark = background == 1
        let bg = dark ? NSColor(srgbRed: 0.13, green: 0.18, blue: 0.18, alpha: 1) : NSColor(srgbRed: 0.95, green: 0.96, blue: 0.94, alpha: 1)
        bg.setFill(); bounds.fill()
        if background == 2 {
            NSColor(white: 0.88, alpha: 1).setFill()
            for j in 0...Int(bounds.height/13) {
                for i in 0...Int(bounds.width/13) where (i+j)%2 == 0 { NSRect(x: i*13, y: j*13, width: 13, height: 13).fill() }
            }
        }
        if position != nil {
            let tone = NSColor(srgbRed: 0.93, green: 0.33, blue: 0.28, alpha: 1)
            for r: CGFloat in [30,18,6] {
                let dot = NSBezierPath(ovalIn: CGRect(x: target.x-r, y: target.y-r, width: 2*r, height: 2*r))
                tone.withAlphaComponent(r == 6 ? 0.98 : 0.10).setFill(); dot.fill()
                tone.withAlphaComponent(0.5).setStroke(); dot.stroke()
            }
        }
        let caption = (position == nil ? "将鼠标移入这里试用" : (hit ?? "试着点一下红心")) as NSString
        let ink = dark ? NSColor.white : NSColor(srgbRed: 0.21, green: 0.33, blue: 0.30, alpha: 1)
        let attributes: [NSAttributedString.Key:Any] = [.foregroundColor: ink, .font: NSFont.systemFont(ofSize: 12, weight: .medium)]
        let w = caption.size(withAttributes: attributes).width
        caption.draw(at: NSPoint(x: (bounds.width-w)/2,y: 9), withAttributes: attributes)
    }
}

struct Stage: NSViewRepresentable {
    let plan: Plan
    let index: Int
    let background: Int
    let follower: Follower
    func makeNSView(context: Context) -> StageView { StageView(frame: .zero) }
    func updateNSView(_ view: StageView, context: Context) { view.configure(plan, index: index, bg: background, follower: follower) }
    static func dismantleNSView(_ view: StageView, coordinator: ()) { view.leave() }
}
