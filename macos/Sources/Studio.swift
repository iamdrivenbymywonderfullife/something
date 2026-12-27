import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Studio: ObservableObject {
    let library: Library
    let appIcon: NSImage
    let movies: MovieStore
    let reader: PointerReader
    let follower: Follower
    private let settings: UserDefaults?
    @Published private(set) var shelf: Shelf
    @Published var slot = 0
    @Published var background = 0
    @Published var fixed = false
    @Published var gallery = false
    @Published var importing = false
    @Published private(set) var hint = ""
    @Published private(set) var current: Int? = nil
    @Published private(set) var activePlan: Plan? = nil
    @Published private(set) var seconds: Int? = nil
    @Published private var undoStacks: [String:[Plan]] = [:]
    private var countTimer: Timer?
    private var hintTask: DispatchWorkItem?
    var didChangeSession: (() -> Void)?
    var plan: Plan { shelf[shelf.current] }
    var book: Book { library.books[shelf.current]! }
    var selected: Sticker? { library.byID[plan.picks[slot]] }
    var active: Bool { activePlan != nil }
    var changed: Bool { active && (activePlan != plan || follower.pinned != (fixed ? slot : nil)) }
    var canEnable: Bool { fixed ? selected != nil : plan.count > 0 }
    var canUndo: Bool { !(undoStacks[shelf.current] ?? []).isEmpty }
    var status: String {
        if let seconds = seconds { return "桌面试用 · \(seconds) 秒" }
        if let p = activePlan { return "跟随中 · " + library.books[p.role]!.title }
        return "仅预览"
    }
    var message: String {
        if !hint.isEmpty { return hint }
        if let applied = activePlan {
            if changed { return "当前选图已更改，点击「更新跟随」后才会生效。" }
            if let i = current {
                let name = library.books[applied.role]!.steps[i].name
                return "\(name)  ·  \(applied.picks[i] == "-" ? "已跳过" : applied.picks[i])  ·  在此窗口按 Esc 或用菜单栏图标停止"
            }
            return "当前指针未识别，可切换到「固定当前表情」。"
        }
        return "单击预览，双击换图。确认启用后才会跟随系统鼠标。"
    }
    init(_ library: Library, settings: UserDefaults? = .standard) {
        self.library = library
        // Loading a bundle asset avoids blocking the window on the system icon lookup service.
        appIcon = NSImage(contentsOf: library.root.appendingPathComponent("Header.png")) ?? NSImage(size: NSSize(width: 39,height: 39))
        self.settings = settings
        let store = MovieStore(library)
        movies = store
        reader = PointerReader(store)
        follower = Follower(store: store, reader: reader)
        shelf = library.restore(from: settings?.data(forKey: Library.defaultsKey))
        follower.expired = { [weak self] in self?.stopped("试用已结束，桌面动图已关闭。") }
        follower.statusChanged = { [weak self] i in self?.current = i }
    }
    private func save() {
        if let data = try? JSONEncoder().encode(shelf) { settings?.set(data, forKey: Library.defaultsKey) }
    }
    func note(_ text: String) {
        hintTask?.cancel()
        hint = text
        let clear = DispatchWorkItem { [weak self] in self?.hint = "" }
        hintTask = clear
        DispatchQueue.main.asyncAfter(deadline: .now()+3.5, execute: clear)
    }
    func switchTo(_ role: String) {
        guard library.books[role] != nil, shelf.current != role else { return }
        shelf.current = role
        slot = 0; hint = ""; save()
    }
    private func update(_ p: Plan, undo: Bool = true) {
        guard library.books[p.role]?.accepts(p) == true else { return }
        let old = shelf[p.role]
        if undo && old != p {
            var records = undoStacks[p.role] ?? []
            records.append(old)
            undoStacks[p.role] = Array(records.suffix(40))
        }
        var next = shelf
        next.current = p.role
        next[p.role] = p
        shelf = next
        hint = ""
        save()
    }
    func setSize(_ value: Int) {
        var p = plan
        p.size = min(128,max(32,value))
        update(p, undo: false)
    }
    func choose(_ id: String) {
        var p = plan
        p.picks[slot] = id
        update(p)
    }
    func style(_ key: String) {
        var p = plan; p.style = key; update(p)
    }
    func undo() {
        guard let p = undoStacks[shelf.current]?.popLast() else { return }
        update(p, undo: false)
    }
    func reset() { update(book.initial) }
    func loadText(_ text: String) throws {
        let p = try library.parse(text)
        update(p)
        slot = 0
        note("已导入\(book.title)的选图，只更新预览。")
    }
    func copyProfile() {
        let clip = NSPasteboard.general
        clip.clearContents()
        note(clip.setString(plan.link, forType: .string) ? "方案链接已复制，可以在网页、Windows 或 Mac 上打开。" : "暂时无法复制，请导出清单。")
    }
    func export() {
        let panel = NSSavePanel()
        panel.title = "导出方案清单"
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(book.title)-\(plan.label)-\(plan.size)pt.txt"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try library.report(plan).write(to: file, atomically: true, encoding: .utf8)
            note("已保存清单，可在 Mac 或 Windows 版导入。")
        } catch { note(error.localizedDescription) }
    }
    func help() {
        let alert = NSAlert()
        alert.messageText = "如何使用动态鼠标"
        alert.informativeText = "单击状态，再移入右侧试用。双击可换表情。自嘲熊使用 Mac 原指针，噜噜可以用小橘叶或棒棒糖。默认 95 点，适配 Retina。\n\n桌面模式保留原指针和点击位置，在旁边显示动图和噜噜标记。支持 15 个状态。拖动窗口边缘或四角可试用四种调整方向。部分自绘指针可能无法识别，可改用「固定当前表情」。\n\n网页与 Windows 清单按编号对应，部分状态采用 Mac 的名称和用途。导入只读取你粘贴的文字。\n\n试用 15 秒后自动停止。启用后可最小化窗口，在菜单栏停止，或回到主窗口按 Esc。关闭窗口或退出应用即停止。"
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }
    func confirm(trial: Bool) {
        guard canEnable, (!trial || !active) else { return }
        let chosen = plan
        let mode = fixed ? "固定 · \(book.steps[slot].name) \(chosen.picks[slot])" : "自动切换 · \(chosen.count) 个状态"
        let alert = NSAlert()
        alert.messageText = trial ? "在桌面上试用 15 秒？" : (active ? "更新正在跟随的动图？" : "启用桌面跟随？")
        let duration = trial ? "15 秒后自动停止。" : "最小化可继续使用，关闭窗口或退出即停止。"
        alert.informativeText = "\(book.title)  ·  \(chosen.label)  ·  \(chosen.size) pt\n\(mode)\n\n保留 Mac 原指针，动图出现在旁边，不拦截点击。\(duration)\n\n可从菜单栏停止，或在此窗口按 Esc。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: trial ? "开始试用" : "确认启用")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        activate(chosen, pin: fixed ? slot : nil, duration: trial ? 15 : nil)
    }
    private func activate(_ p: Plan, pin: Int?, duration: TimeInterval?) {
        countTimer?.invalidate(); countTimer = nil
        hint = ""
        follower.start(p, fixedSlot: pin, duration: duration)
        activePlan = follower.plan
        current = follower.current
        seconds = follower.remaining
        if seconds != nil {
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    let remaining = self.follower.remaining
                    if self.seconds != remaining { self.seconds = remaining }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            countTimer = timer
        }
        didChangeSession?()
    }
    private func stopped(_ text: String) {
        countTimer?.invalidate(); countTimer = nil
        activePlan = nil; seconds = nil; current = nil
        note(text)
        didChangeSession?()
    }
    func stop() { follower.stop(); stopped("桌面跟随已停止，选图仍保留在本机。") }
}
