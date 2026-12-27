import AppKit
import SwiftUI

@MainActor final class Desktop: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private(set) var studio: Studio?
    private(set) var window: NSWindow?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let root = Bundle.main.resourceURL else { throw StudioError.invalid("应用资源不完整。") }
            try open(root: root, settings: .standard)
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法打开动态鼠标"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
        }
    }
    private func stage(_ message: String) {
        #if STUDIO_TEST
        print(message)
        #endif
    }
    func open(root: URL, settings: UserDefaults?) throws {
        stage("Read verified library")
        let data = try Library(root: root)
        stage("Initialize cursor detection")
        let studio = Studio(data, settings: settings)
        self.studio = studio
        studio.didChangeSession = { [weak self] in self?.refreshMenuBar() }
        stage("Set up application menu")
        makeMenus()
        stage("Window and appearance")
        let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1110,height: 760),
            styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "动态鼠标  ·  自嘲熊与水豚噜噜"
        window.contentMinSize = NSSize(width: 938,height: 650)
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        stage("Create SwiftUI interface")
        window.contentView = NSHostingView(rootView: HomeView(studio: studio))
        stage("Set visible bounds")
        let display = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1200,height: 850)
        window.setContentSize(NSSize(width: min(1110,max(938,display.width-36)), height: min(760,max(650,display.height-52))))
        window.delegate = self
        self.window = window
        stage("Center window")
        window.center()
        stage("Display window")
        window.makeKeyAndOrderFront(nil)
        stage("Window is ready")
    }
    private func makeMenus() {
        let main = NSMenu()
        let app = NSMenu(title: "动态鼠标")
        let edit = NSMenu(title: "编辑")
        let win = NSMenu(title: "窗口")
        for menu in [app, edit, win] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            main.addItem(item)
            item.submenu = menu
        }
        app.addItem(withTitle: "关于动态鼠标", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "使用说明", action: #selector(showHelp), keyEquivalent: "?").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "停止桌面跟随", action: #selector(stop), keyEquivalent: "\u{1b}").target = self
        app.items.last?.keyEquivalentModifierMask = []
        app.addItem(withTitle: "隐藏动态鼠标", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "退出动态鼠标", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        edit.addItem(withTitle: "撤销", action: #selector(undo(_:)), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        win.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "关闭并停止跟随", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }
    private func refreshMenuBar() {
        if let item = statusItem { NSStatusBar.system.removeStatusItem(item); statusItem = nil }
        guard let studio = studio, let plan = studio.activePlan else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "动态鼠标")
        if item.button?.image == nil { item.button?.title = "◎" }
        item.button?.toolTip = "动态鼠标 · " + studio.book.title
        let menu = NSMenu()
        let title = studio.library.books[plan.role]!.title + "   ·   \(plan.size) pt"
        menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "打开动态鼠标", action: #selector(bringForward), keyEquivalent: "").target = self
        menu.addItem(withTitle: "停止桌面跟随", action: #selector(stopFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "退出动态鼠标", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }
    @objc func bringForward() {
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func showHelp() { studio?.help() }
    @objc func stopFromMenu() { studio?.stop() }
    @objc func stop() {
        if studio?.gallery == true { studio?.gallery = false; return }
        if studio?.importing == true { studio?.importing = false; return }
        if studio?.active == true { studio?.stop() }
    }
    @objc func undo(_ sender: Any?) { studio?.undo() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { bringForward(); return true }
    func windowWillClose(_ notification: Notification) { studio?.follower.stop(); NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { studio?.follower.stop() }
}

#if !STUDIO_TEST
@main
struct Runner {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let controller = Desktop()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}
#endif
