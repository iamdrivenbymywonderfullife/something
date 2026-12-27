import AppKit
import SwiftUI

@main struct CheckWindow {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        do { try run() }
        catch { fputs("Window test failed: \(error.localizedDescription)\n",stderr); exit(1) }
    }
    static func expect(_ value: Bool, _ note: String) throws {
        if !value { throw StudioError.invalid(note) }
    }
    @MainActor static func wait(_ t: TimeInterval = 0.45) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
    @MainActor static func children(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap { children($0) } }
    @MainActor static func snapshot(_ view: NSView, name: String) throws {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw StudioError.invalid("Cannot capture window") }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let bytes = rep.representation(using: .png, properties: [:]), bytes.count > 12000 else { throw StudioError.invalid("Empty preview image: \(name)") }
        let url = URL(fileURLWithPath: "build/\(name).png")
        try bytes.write(to: url)
        print("Window \(name), \(rep.pixelsWide)x\(rep.pixelsHigh), \(bytes.count) bytes")
    }
    @MainActor static func run() throws {
        let desktop = Desktop()
        try desktop.open(root: URL(fileURLWithPath: "build/Resources", isDirectory: true), settings: nil)
        guard let studio = desktop.studio, let window = desktop.window, let view = window.contentView else {
            throw StudioError.invalid("No window")
        }
        try expect(studio.plan.size == 95 && studio.plan.role == "bear" && !studio.active, "Initial preview")
        wait(1.4)
        let avatars = children(view).compactMap { $0 as? AnimatedView }
        let stages = children(view).compactMap { $0 as? StageView }
        var retries = 0
        while avatars.filter(\.hasImage).count < 15 && retries < 10 { wait(0.2); retries += 1 }
        let previous = avatars.map(\.debugIndex)
        wait(0.24)
        let animated = zip(previous,avatars).filter { $0.0 != $0.1.debugIndex }.count
        print("Visible \(window.isVisible) key \(window.isKeyWindow) occlusion \(window.occlusionState.rawValue) photos \(avatars.map(\.debugKey)) frames \(previous) changed \(animated)")
        try expect(animated >= 4, "Only \(animated) animated cards advanced")
        try expect(avatars.filter(\.hasImage).count >= 12, "Missing cards (\(avatars.filter(\.hasImage).count) / \(avatars.count))")
        try expect(stages.count == 1 && stages[0].bounds.width > 245 && stages[0].bounds.height > 145, "Stage area")
        try snapshot(view, name: "mac-bear")
        studio.slot = 3
        studio.choose("-"); wait(0.1)
        try expect(studio.selected == nil && studio.plan.count == 11, "Keep original pointer")
        studio.switchTo("lulu")
        studio.style("candy")
        studio.setSize(112)
        studio.slot = 1
        studio.choose("L092")
        studio.undo()
        try expect(studio.plan.style == "candy" && studio.selected?.id == "L123", "Undo")
        studio.switchTo("bear")
        try expect(studio.plan.picks[3] == "-" && studio.plan.size == 95, "Profile separation")
        studio.undo()
        try expect(studio.plan.count == 12, "Undo bear")
        studio.switchTo("lulu")
        try expect(studio.plan.size == 112, "Independent sizes")
        studio.setSize(95)
        wait(1)
        try snapshot(view, name: "mac-candy")
        studio.style("orange")
        studio.background = 1
        wait(0.8)
        try snapshot(view, name: "mac-lulu")
        window.setContentSize(NSSize(width: 938,height: 650)); wait()
        try snapshot(view,name: "mac-small")
        studio.gallery = true; wait(0.7)
        try expect(window.attachedSheet != nil, "Gallery did not appear")
        if let sheet = window.attachedSheet?.contentView { try snapshot(sheet,name: "mac-library") }
        studio.gallery = false; wait()
        studio.importing = true; wait()
        try expect(window.attachedSheet != nil, "Import did not appear")
        try studio.loadText(studio.library.books["bear"]!.initial.link)
        studio.importing = false; wait()
        try expect(!studio.active && !studio.follower.active && studio.plan.role == "bear", "Import must not enable desktop")
        print("Window passed on \(ProcessInfo.processInfo.operatingSystemVersionString), \(avatars.count) images, switching, undo, preview, gallery and import")
        window.orderOut(nil)
    }
}
