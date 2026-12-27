import AppKit
import SwiftUI

@main struct CheckWindow {
    @MainActor static func main() {
        setbuf(stdout, nil)
        print("Starting AppKit window test")
        DispatchQueue.global().asyncAfter(deadline: .now()+55) {
            fputs("AppKit window check exceeded 55s\n", stderr)
            exit(2)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            do { try await run(); exit(0) }
            catch { fputs("Window test failed: \(error.localizedDescription)\n",stderr); exit(1) }
        }
        app.run()
    }
    static func expect(_ value: Bool, _ note: String) throws {
        if !value { throw StudioError.invalid(note) }
    }
    @MainActor static func wait(_ t: TimeInterval = 0.45) async { try? await Task.sleep(nanoseconds: UInt64(t * 1_000_000_000)) }
    @MainActor static func children(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap { children($0) } }
    @MainActor static func snapshot(_ view: NSView, name: String) throws {
        print("Capturing \(name)")
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw StudioError.invalid("Cannot capture window") }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let bytes = rep.representation(using: .png, properties: [:]), bytes.count > 12000 else { throw StudioError.invalid("Empty preview image: \(name)") }
        let url = URL(fileURLWithPath: "build/\(name).png")
        try bytes.write(to: url)
        print("Window \(name), \(rep.pixelsWide)x\(rep.pixelsHigh), \(bytes.count) bytes")
    }
    @MainActor static func run() async throws {
        print("Opening a preview with isolated settings")
        let desktop = Desktop()
        try desktop.open(root: URL(fileURLWithPath: "build/Resources", isDirectory: true), settings: nil)
        guard let studio = desktop.studio, let window = desktop.window, let view = window.contentView else {
            throw StudioError.invalid("No window")
        }
        try expect(studio.plan.size == 95 && studio.plan.role == "bear" && !studio.active, "Initial preview")
        print("Waiting for decoded thumbnails")
        await wait(1.4)
        let avatars = children(view).compactMap { $0 as? AnimatedView }
        let stages = children(view).compactMap { $0 as? StageView }
        var retries = 0
        while avatars.filter(\.hasImage).count < 15 && retries < 10 { await wait(0.2); retries += 1 }
        let previous = avatars.map(\.debugIndex)
        await wait(0.24)
        let animated = zip(previous,avatars).filter { $0.0 != $0.1.debugIndex }.count
        print("Visible \(window.isVisible) key \(window.isKeyWindow) occlusion \(window.occlusionState.rawValue) photos \(avatars.map(\.debugKey)) frames \(previous) changed \(animated)")
        try expect(animated >= 4, "Only \(animated) animated cards advanced")
        try expect(avatars.filter(\.hasImage).count >= 15, "Missing cards (\(avatars.filter(\.hasImage).count) / \(avatars.count))")
        try expect(stages.count == 1 && stages[0].bounds.width > 245 && stages[0].bounds.height > 145, "Stage area")
        for id in ["B069", "B068", "B052"] {
            try expect(avatars.contains { $0.debugKey == id + ".movie" && $0.hasImage }, "Missing new bear card: " + id)
        }
        studio.slot = 13; await wait()
        try snapshot(view, name: "mac-bear")
        studio.slot = 3
        studio.choose("-"); await wait(0.1)
        try expect(studio.selected == nil && studio.plan.count == 14, "Keep original pointer")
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
        try expect(studio.plan.count == 15, "Undo bear")
        studio.switchTo("lulu")
        try expect(studio.plan.size == 112, "Independent sizes")
        studio.setSize(95)
        studio.slot = 14
        await wait(1)
        try expect(studio.selected?.id == "L004", "New diagonal")
        try snapshot(view, name: "mac-candy")
        studio.style("orange")
        studio.slot = 12
        try expect(studio.selected?.id == "L077", "Vertical")
        studio.background = 1
        await wait(0.8)
        try snapshot(view, name: "mac-lulu")
        studio.slot = 13
        try expect(studio.selected?.id == "L036", "Horizontal")
        window.setContentSize(NSSize(width: 938,height: 650)); await wait()
        try snapshot(view,name: "mac-small")
        print("Checking gallery")
        studio.gallery = true; await wait(0.7)
        try expect(window.attachedSheet != nil, "Gallery did not appear")
        if let sheet = window.attachedSheet?.contentView { try snapshot(sheet,name: "mac-library") }
        studio.gallery = false; await wait()
        print("Checking import")
        studio.importing = true; await wait()
        try expect(window.attachedSheet != nil, "Import did not appear")
        try studio.loadText(studio.library.books["bear"]!.initial.link)
        studio.importing = false; await wait()
        try expect(!studio.active && !studio.follower.active && studio.plan.role == "bear", "Import must not enable desktop")
        print("Window passed on \(ProcessInfo.processInfo.operatingSystemVersionString), \(avatars.count) images, switching, undo, preview, gallery and import")
        window.orderOut(nil)
        withExtendedLifetime(desktop) {}
    }
}
