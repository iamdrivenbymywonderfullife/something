import AppKit
import SwiftUI
import QuartzCore
import ImageIO

final class Movie {
    let frames: [CGImage]
    let starts: [Double]
    let duration: Double
    let cost: Int

    init(library: Library, sticker a: Sticker, still: Bool) throws {
        let file = library.root.appendingPathComponent("Art/\(a.id).png")
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              CGImageSourceGetCount(source) == a.times.count else {
            throw StudioError.invalid("无法读取动图 \(a.id)。")
        }
        var images: [CGImage] = [], stamps: [Double] = []
        let total = Double(a.times.reduce(0, +))
        var ms = 0.0, memory = 0
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        for i in a.times.indices {
            guard let frame = CGImageSourceCreateImageAtIndex(source, i, options),
                  frame.width == a.width, frame.height == a.height else {
                throw StudioError.invalid("\(a.id) 的第 \(i+1) 帧无效。")
            }
            images.append(frame)
            stamps.append(ms / 1000)
            ms += Double(a.times[i])
            memory += frame.height * frame.bytesPerRow
            if still { break }
        }
        frames = images
        starts = stamps
        duration = total / 1000
        cost = memory
    }

    func sample(at time: TimeInterval) -> (frame: Int, delay: TimeInterval) {
        let t = max(0,time).truncatingRemainder(dividingBy: duration)
        var lo = 0, hi = starts.count
        while hi - lo > 1 {
            let mid = (lo + hi) >> 1
            if starts[mid] <= t { lo = mid } else { hi = mid }
        }
        return (lo, (hi < starts.count ? starts[hi] : duration) - t)
    }
}

// Schedule just the next original frame boundary. A delayed main loop skips ahead instead of accumulating drift.
@MainActor final class FramePlayer {
    private let layer: CALayer
    private var movie: Movie?
    private var start: TimeInterval = 0
    private var timer: Timer?
    private(set) var index = -1
    private var generation = 0
    init(layer: CALayer) { self.layer = layer }
    func play(_ movie: Movie?, paused: Bool = false) {
        timer?.invalidate(); timer = nil
        self.movie = movie
        generation += 1
        start = CACurrentMediaTime()
        index = -1
        if paused, let first = movie?.frames.first {
            index = 0
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.contents = first
            CATransaction.commit()
        } else { step() }
    }
    private func step() {
        let now = CACurrentMediaTime()
        let tick = movie?.sample(at: now-start)
        let newIndex = tick?.frame ?? -1
        if newIndex != index || movie == nil {
            index = newIndex
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.contents = movie.map { $0.frames[newIndex] }
            CATransaction.commit()
        }
        guard let clip = movie, clip.frames.count > 1, let next = tick else { return }
        let token = generation
        let delay = max(0.002,next.delay)
        let timer = Timer(fire: Date().addingTimeInterval(delay), interval: 0, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.generation == token else { return }
                self.step()
            }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

final class MovieStore {
    let library: Library
    private let work = DispatchQueue(label: "pointer.frames", qos: .userInitiated)
    private let cache = NSCache<NSString, Movie>()
    private var marks: [String:NSImage] = [:]

    init(_ library: Library) {
        self.library = library
        cache.totalCostLimit = 110 * 1024 * 1024
        cache.countLimit = 100
    }

    func read(_ id: String, still: Bool = false) -> Movie? {
        guard let item = library.byID[id] else { return nil }
        let key = (id + (still ? ".first" : ".movie")) as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let movie = try? Movie(library: library, sticker: item, still: still) else { return nil }
        cache.setObject(movie, forKey: key, cost: movie.cost)
        return movie
    }

    func load(_ id: String, still: Bool, completion: @escaping (Movie?) -> Void) {
        work.async { [self] in
            let movie = autoreleasepool { read(id, still: still) }
            DispatchQueue.main.async { completion(movie) }
        }
    }

    // Each source is a 48-point canvas whose marker is in its top-left quadrant.
    @MainActor func mark(_ style: String, _ index: Int) -> NSImage? {
        guard ["orange", "candy"].contains(style), library.books["lulu"]?.steps.indices.contains(index) == true else { return nil }
        let name = style + "/" + String(format: "%02d.png", index + 1)
        if let image = marks[name] { return image }
        guard let original = NSImage(contentsOf: library.root.appendingPathComponent("Tips/" + name)) else { return nil }
        let size = NSSize(width: 26, height: 26)
        let image = NSImage(size: size, flipped: false) { rect in
            let ratio = original.size.width / 48
            let src = NSRect(x: 0, y: original.size.height - 26 * ratio, width: 26 * ratio, height: 26 * ratio)
            original.draw(in: rect, from: src, operation: .sourceOver, fraction: 1)
            return true
        }
        marks[name] = image
        return image
    }
}

final class AnimatedView: NSView {
    private var request = ""
    private var generation = 0
    private let content = CALayer()
    private lazy var player = FramePlayer(layer: content)
    private var movie: Movie?
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(content)
        content.contentsGravity = .resizeAspect
        content.minificationFilter = .trilinear
        content.magnificationFilter = .linear
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        content.frame = bounds
        content.contentsScale = window?.backingScaleFactor ?? 2
        CATransaction.commit()
    }
    func display(_ id: String, using store: MovieStore, still: Bool = false) {
        let key = id + (still ? ".first" : ".movie")
        guard request != key else { return }
        request = key
        generation += 1
        let ticket = generation
        movie = nil
        player.play(nil)
        guard id != "-" else { return }
        store.load(id, still: still) { [weak self] movie in
            guard let view = self, view.generation == ticket else { return }
            view.movie = movie
            view.updatePlayback()
        }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let names: [Notification.Name] = [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification,
                                           NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification]
        for name in names {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
            if let win = window {
                NotificationCenter.default.addObserver(self, selector: #selector(updatePlayback), name: name, object: win)
            }
        }
        updatePlayback()
    }
    @objc func updatePlayback() {
        let visible = window.map { $0.isVisible && !$0.isMiniaturized } ?? false
        player.play(movie, paused: !visible)
    }
    func clear() {
        generation += 1
        request = ""
        movie = nil
        player.play(nil)
    }
    var hasImage: Bool { content.contents != nil }
    #if STUDIO_TEST
    var debugIndex: Int { player.index }
    var debugKey: String { request }
    #endif
}

struct ClipView: NSViewRepresentable {
    let id: String
    let store: MovieStore
    var still = false
    func makeNSView(context: Context) -> AnimatedView { AnimatedView(frame: .zero) }
    func updateNSView(_ view: AnimatedView, context: Context) { view.display(id, using: store, still: still) }
    static func dismantleNSView(_ view: AnimatedView, coordinator: ()) { view.clear() }
}
