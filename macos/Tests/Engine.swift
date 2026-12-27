import AppKit
import Foundation
import QuartzCore

@main
struct EngineTests {
    @MainActor static func main() {
        do { try run() }
        catch { fputs("Engine test failed: \(error.localizedDescription)\n", stderr); exit(1) }
    }
    static func expect(_ ok: Bool, _ message: String) throws {
        if !ok { throw StudioError.invalid(message) }
    }
    @MainActor static func run() throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let lib = try Library(root: root)
        let store = MovieStore(lib)
        let reader = PointerReader(store)
        var test = lib.restore(from: nil)
        try expect(test.bear.size == 95 && test.lulu.size == 95, "Sizes")
        var tests = 0
        for role in ["bear", "lulu"] {
            for variant in role == "bear" ? ["bear"] : ["orange", "candy"] {
                var p = test[role]
                p.style = variant
                for size in 32...128 {
                    p.size = size
                    let restored = try lib.parse(p.link)
                    try expect(restored == p, "Link round trip")
                    tests += 1
                }
                p.picks[4] = "-"
                let text = lib.report(p).split(separator: "\n").dropLast().joined(separator: "\n")
                let plain = try lib.parse(text)
                try expect(plain == p, "Plain text import")
                try expect(lib.books[role]!.accepts(p), "Skip")
                for i in 0..<12 {
                    if i != 4 && role == "lulu" {
                        let icon = reader.preview(p, slot: i)
                        let hot = lib.books[role]!.steps[i].hot
                        try expect(icon.hotSpot.x == CGFloat(hot[0]) && icon.hotSpot.y == CGFloat(hot[1]), "Cursor hot spot")
                    }
                }
            }
        }
        let wrong = test.bear.link.replacingOccurrences(of: test.bear.picks[0], with: test.lulu.picks[0])
        for value in [wrong, "", "https://example.org/bear/?set=B011", test.lulu.link + "0", "01 正常选择　L021"] {
            try expect((try? lib.parse(value)) == nil, "Malformed selection accepted")
        }
        test.bear.picks[0] = "-"
        test.lulu.style = "candy"
        let reload = lib.restore(from: try JSONEncoder().encode(test))
        try expect(reload.bear == test.bear && reload.lulu == test.lulu, "Preference round trip")
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: -1920, y: -180, width: 1920, height: 1080), CGRect(x: 90, y: 900, width: 1024, height: 768)]
        var boundaries = 0
        for rect in screens {
            for size in 32...128 {
                let side = CGFloat(size)
                for x in [rect.minX, rect.midX, rect.maxX-0.5] {
                    for y in [rect.minY+0.5, rect.midY, rect.maxY] {
                        let p = CGPoint(x: x, y: y)
                        let o = Tracking.origin(p, side: side, in: rect)
                        let frame = CGRect(origin: o, size: NSSize(width: side, height: side))
                        try expect(rect.contains(frame) && !frame.contains(p), "Offscreen pointer or click point covered")
                        boundaries += 1
                    }
                }
            }
        }
        let layer = CALayer()
        guard let clip = store.read("L083") else { throw StudioError.invalid("Movie decoding failed") }
        let player = FramePlayer(layer: layer)
        try expect(clip.frames.count == 200 && clip.starts.first == 0 && clip.starts.last! < clip.duration, "APNG timing")
        for (i,t) in clip.starts.enumerated() { try expect(clip.sample(at: t + 0.0001).frame == i, "Unexpected frame at index \(i)") }
        try expect(clip.sample(at: clip.duration + 0.001).frame == 0, "Loop timing")
        player.play(clip)
        try expect(player.index == 0 && layer.contents != nil, "First frame missing")
        RunLoop.main.run(until: Date().addingTimeInterval(0.22))
        try expect(player.index > 0 && (layer.contents as AnyObject?) === clip.frames[player.index], "Frame did not advance")
        player.play(nil)
        try expect(layer.contents == nil, "Player did not stop")
        var correct = 0
        for (i, standard) in PointerReader.standards.enumerated() {
            if reader.recognize(standard) == i { correct += 1 }
            else { print("Distinct AppKit template unavailable at slot \(i+1)") }
        }
        try expect(correct >= 10, "Only \(correct) distinct cursor templates")
        let follower = Follower(store: store, reader: reader)
        try expect(!follower.active && !follower.panel.isVisible && follower.panel.ignoresMouseEvents && !follower.panel.canBecomeKey, "Launch state or window hit testing")
        // Only use this disposable test session. No modification of system cursor settings.
        var didExpire = false
        follower.expired = { didExpire = true }
        follower.start(test.lulu, fixedSlot: 0, duration: 0.15)
        try expect(follower.active && follower.current == 0, "Trial did not start")
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        try expect(didExpire && !follower.active && !follower.panel.isVisible, "Trial did not exit")
        follower.start(test.lulu, fixedSlot: 3, duration: 0.10)
        follower.start(test.lulu, fixedSlot: 2, duration: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        try expect(follower.active && follower.current == 2 && follower.panel.isVisible && follower.art.hasImage, "Incorrect timer or panel visibility")
        follower.stop()
        try expect(!follower.active && !follower.panel.isVisible, "Manual restore")
        print("Passed \(tests) shared plans, \(boundaries) screen placements, \(correct)/12 AppKit cursors, animation, timed trial and stop")
    }
}
