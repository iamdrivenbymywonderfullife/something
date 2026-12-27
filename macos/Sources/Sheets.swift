import SwiftUI
import AppKit

struct GalleryView: View {
    @ObservedObject var studio: Studio
    @State private var query = ""
    @State private var noWords = false
    @State private var choice = ""
    @State private var hoverID = ""
    private var slot: Slot { studio.book.steps[studio.slot] }
    private var filtered: [Sticker] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let recommended = Set(slot.options)
        let list = studio.book.items.filter { item in
            if noWords && item.words { return false }
            if term.isEmpty { return true }
            let roles = studio.book.steps.filter { $0.options.contains(item.id) }.map { $0.name + $0.original }
            return ([item.title,item.id,item.terms] + roles).joined(separator: " ").localizedCaseInsensitiveContains(term)
        }
        return list.filter { recommended.contains($0.id) } + list.filter { !recommended.contains($0.id) }
    }
    private func select(_ value: String) {
        guard studio.library.byID[value] != nil else { return }
        studio.choose(value)
        studio.gallery = false
    }
    var body: some View {
        let tone = Palette.tone(studio.plan)
        let results = filtered
        let current = results.first(where: { $0.id == choice }) ?? results.first
        return VStack(alignment: .leading,spacing: 14) {
            HStack {
                Text("为「\(slot.name)」选表情").font(.system(size: 20, weight: .bold))
                SmallLabel(text: "\(studio.book.title) · \(results.count) 张", tint: tone)
                Spacer()
                Button("取消") { studio.gallery = false }.buttonStyle(Pill(compact: true)).keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundColor(Palette.muted)
                TextField("搜编号、动作或鼠标状态",text: $query).textFieldStyle(.roundedBorder)
                Toggle("无明显配字", isOn: $noWords).toggleStyle(.checkbox)
            }
            HStack(alignment: .top,spacing: 16) {
                ScrollView {
                    if results.isEmpty {
                        Text("没有匹配的动图，请换个关键词。 ").foregroundColor(Palette.muted).padding(.top,80)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(),spacing: 9),count: 4),spacing: 9) {
                        ForEach(results) { item in
                            VStack(spacing: 4) {
                                ClipView(id: item.id, store: studio.movies, still: hoverID != item.id && current?.id != item.id)
                                    .frame(width: 94, height: 88).allowsHitTesting(false)
                                Text(item.id).font(.system(size: 11,weight: .medium)).foregroundColor(Palette.muted)
                            }
                            .frame(maxWidth: .infinity).padding(6)
                            .background(RoundedRectangle(cornerRadius: 12).fill(item.id == current?.id ? tone.opacity(0.10) : Color.white))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(current?.id == item.id || hoverID == item.id ? tone : Palette.line))
                            .contentShape(Rectangle()).help(item.title)
                            .onHover { inside in
                                if inside { hoverID = item.id } else if hoverID == item.id { hoverID = "" }
                            }
                            .onTapGesture(count: 2) { select(item.id) }.onTapGesture { choice = item.id }
                            .accessibilityElement(children: .ignore).accessibilityLabel(item.id + " " + item.title)
                            .accessibilityAddTraits(.isButton).accessibilityAction { choice = item.id }
                        }
                    }.padding(3).padding(.trailing,5)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let item = current {
                    VStack(alignment: .leading,spacing: 11) {
                        HStack {
                            SmallLabel(text: item.id,tint: tone)
                            Spacer()
                            if slot.options.contains(item.id) { Text("适合这个状态").font(.caption).foregroundColor(tone) }
                        }
                        ClipView(id: item.id, store: studio.movies).frame(width: 188,height: 181)
                        Text(item.title).font(.system(size: 15,weight: .semibold)).lineLimit(2)
                        Text("\(item.times.count) 帧   ·   \(String(format:"%.2g",item.seconds)) 秒")
                        Text(item.tag + (item.words ? "  ·  含配字或水印" : ""))
                        Spacer(minLength: 0)
                        Button { select(item.id) } label: { Text("使用这张").frame(maxWidth: .infinity) }
                            .buttonStyle(Pill(tint: tone,solid: true)).keyboardShortcut(.defaultAction)
                    }.font(.system(size: 12)).frame(width: 193).padding(14).modifier(WhitePanel())
                }
            }
            Text("适合当前状态的表情排在前面。悬停看动图，单击放大，双击选用。").font(.system(size:12)).foregroundColor(Palette.muted)
        }
        .onAppear { choice = studio.selected?.id ?? slot.pick }
        .padding(22).frame(width: 794,height: 562).background(Palette.paper)
        .foregroundColor(Palette.ink).tint(tone).environment(\.colorScheme,.light)
    }
}

struct ImportView: View {
    @ObservedObject var studio: Studio
    @State private var text = ""
    @State private var warning = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("导入选图方案").font(.system(size: 20, weight: .bold))
            Text("粘贴网页、Windows 或 Mac 版复制的方案链接，也可以粘贴 15 项清单。兼容旧版 12 项。")
            TextEditor(text: $text).focused($focused).font(.system(size: 13))
                .padding(9).frame(height: 176).background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.line))
            Text(warning.isEmpty ? "只在本机解析，按编号对应到 Mac 的 15 个状态。导入后可以撤销。" : warning)
                .font(.system(size: 12)).foregroundColor(warning.isEmpty ? Palette.muted : Color.red)
            HStack {
                Button("从剪贴板粘贴") { text = NSPasteboard.general.string(forType: .string) ?? ""; warning = "" }
                    .buttonStyle(Pill(compact: true))
                Spacer()
                Button("取消") { studio.importing = false }.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                Button("导入预览") {
                    do { try studio.loadText(text); studio.importing = false }
                    catch { warning = error.localizedDescription }
                }.buttonStyle(Pill(solid: true)).disabled(text.isEmpty)
            }
        }.padding(24).frame(width: 570).background(Palette.paper).foregroundColor(Palette.ink)
            .environment(\.colorScheme,.light).onAppear { focused = true }
    }
}
