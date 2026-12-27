import AppKit
import SwiftUI

enum Palette {
    static let paper = Color(red: 0.956, green: 0.965, blue: 0.946)
    static let ink = Color(red: 0.10, green: 0.21, blue: 0.18)
    static let muted = Color(red: 0.31, green: 0.39, blue: 0.35)
    static let line = Color(red: 0.85, green: 0.89, blue: 0.86)
    static let green = Color(red: 0.06, green: 0.36, blue: 0.28)
    static func tone(_ p: Plan) -> Color {
        if p.style == "orange" { return Color(red: 0.61, green: 0.29, blue: 0.05) }
        if p.style == "candy" { return Color(red: 0.64, green: 0.20, blue: 0.33) }
        return green
    }
}

struct Pill: ButtonStyle {
    var tint = Palette.green
    var solid = false
    var selected = false
    var compact = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        let filled = solid || configuration.isPressed
        return configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .padding(.horizontal, compact ? 10 : 14)
            .frame(height: compact ? 30 : 36)
            .foregroundColor(filled ? .white : selected ? tint : Palette.ink)
            .background(RoundedRectangle(cornerRadius: 10).fill(filled ? tint : selected ? tint.opacity(0.105) : Color.white))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected || filled ? tint.opacity(0.68) : Palette.line, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? 1 : 0.45)
    }
}

struct SmallLabel: View {
    let text: String
    var tint = Palette.green
    var body: some View {
        Text(text).font(.system(size: 12,weight: .medium)).foregroundColor(tint)
            .padding(.horizontal,9).padding(.vertical,5).background(tint.opacity(0.09),in: Capsule())
    }
}

struct WhitePanel: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Color.white, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(Palette.line))
    }
}

struct HeaderBar: View {
    @ObservedObject var studio: Studio
    var body: some View {
        HStack(spacing: 11) {
            Image(nsImage: studio.appIcon).resizable().frame(width: 39,height: 39)
            Text("动态鼠标").font(.system(size: 21,weight: .bold))
            SmallLabel(text: studio.status, tint: studio.active ? Palette.green : Palette.muted)
            Spacer()
            Button("导入方案") { studio.importing = true }.keyboardShortcut("i", modifiers: .command)
            Button("复制方案链接") { studio.copyProfile() }
            Button("导出清单") { studio.export() }.keyboardShortcut("s", modifiers: .command)
            Button { studio.help() } label: { Image(systemName: "questionmark.circle").font(.system(size: 16)) }
                .help("使用说明").accessibilityLabel("使用说明")
        }
        .buttonStyle(Pill(compact: true))
        .padding(.horizontal,21).frame(height: 64).background(Color.white)
    }
}

struct PlanBar: View {
    @ObservedObject var studio: Studio
    var body: some View {
        let plan = studio.plan
        let tone = Palette.tone(plan)
        return HStack(spacing: 10) {
            ForEach(["bear","lulu"], id: \.self) { role in
                Button { studio.switchTo(role) } label: {
                    HStack(spacing: 6) {
                        ClipView(id: role == "bear" ? "B011" : "L092", store: studio.movies, still: true)
                            .frame(width: 28,height: 28)
                        Text(role == "bear" ? "自嘲熊" : "水豚噜噜")
                    }
                }.buttonStyle(Pill(tint: tone, selected: plan.role == role))
            }
            Divider().frame(height: 25).padding(.horizontal,3)
            if plan.role == "bear" {
                HStack(spacing: 9) {
                    Image(nsImage: NSCursor.arrow.image).resizable().scaledToFit().frame(width: 22,height: 23)
                    Text("Mac 原指针").font(.system(size: 13, weight: .semibold))
                }.frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
                ForEach(["orange", "candy"], id: \.self) { variant in
                    Button { studio.style(variant) } label: {
                        HStack(spacing: 5) {
                            if let mark = studio.movies.mark(variant,0) {
                                Image(nsImage: mark).resizable().frame(width: 23,height: 23)
                            }
                            Text(variant == "orange" ? "小橘叶" : "棒棒糖")
                        }
                    }.buttonStyle(Pill(tint: tone, selected: plan.style == variant, compact: true))
                }
                Spacer(minLength: 0)
            }
            Divider().frame(height: 25).padding(.horizontal,3)
            Text("大小").fontWeight(.medium)
            Slider(value: Binding(get: { Double(studio.plan.size) }, set: { studio.setSize(Int($0.rounded())) }), in: 32...128, step: 1)
                .tint(tone).frame(minWidth: 112, idealWidth: 152,maxWidth: 186).accessibilityLabel("动图大小")
            Button { studio.setSize(95) } label: {
                Text("\(plan.size) pt").monospacedDigit().frame(width: 50)
            }.buttonStyle(Pill(tint: tone, selected: true, compact: true)).help("点击恢复为 95 点")
        }.padding(.horizontal,14).frame(height: 62).modifier(WhitePanel())
    }
}

struct StateTile: View {
    @ObservedObject var studio: Studio
    let step: Slot
    @State private var hover = false
    var body: some View {
        let selected = step.id == studio.slot
        let tone = Palette.tone(studio.plan)
        let id = studio.plan.picks[step.id]
        return HStack(spacing: 7) {
            ZStack(alignment: .topLeading) {
                if id != "-" {
                    ClipView(id: id, store: studio.movies)
                        .padding(.leading,10).padding(.top,7).padding(.trailing,2).padding(.bottom,3)
                }
                Image(nsImage: studio.reader.preview(studio.plan, slot: step.id).image)
                    .resizable().scaledToFit().frame(width: id == "-" ? 34 : 21, height: id == "-" ? 34 : 22)
            }
            .frame(maxWidth: 94, maxHeight: 96)
            .allowsHitTesting(false)
            VStack(alignment: .leading,spacing: 8) {
                Text(step.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.84)
                Text(id == "-" ? "已跳过" : id).font(.system(size: 12, design: .rounded)).foregroundColor(Palette.muted)
            }.frame(minWidth: 52, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal,8).padding(.vertical,5).frame(maxWidth: .infinity,maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(selected ? tone.opacity(0.09) : Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? tone : hover ? tone.opacity(0.65) : Palette.line, lineWidth: selected ? 1.5 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { studio.slot = step.id; studio.gallery = true }
        .onTapGesture { studio.slot = step.id }
        .help("\(step.name) · \(studio.library.byID[id]?.title ?? "保留原样")\n单击预览，双击换表情")
        .accessibilityElement(children: .ignore).accessibilityLabel("\(step.name)，\(id)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { studio.slot = step.id }
        .accessibilityAction(named: "换表情") { studio.slot = step.id; studio.gallery = true }
    }
}

struct StateGrid: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                Text("鼠标状态").font(.system(size: 17,weight: .bold))
                Text("已选 \(studio.plan.count) / \(studio.book.steps.count) 项").foregroundColor(Palette.muted).font(.system(size: 12))
                Spacer()
                Button("撤销") { studio.undo() }.disabled(!studio.canUndo).keyboardShortcut("z",modifiers: .command)
                Button("恢复初选") { studio.reset() }.disabled(studio.plan == studio.book.initial)
            }.buttonStyle(Pill(compact: true))
            ForEach(0..<(studio.book.steps.count / 3),id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(0..<3,id: \.self) { column in
                        StateTile(studio: studio, step: studio.book.steps[row*3+column])
                    }
                }.frame(maxWidth: .infinity,maxHeight: .infinity)
            }
        }
    }
}

struct Inspector: View {
    @ObservedObject var studio: Studio
    var body: some View {
        let p = studio.plan
        let step = studio.book.steps[studio.slot]
        let current = studio.selected
        let tone = Palette.tone(p)
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("\(step.number)   \(step.name)").font(.system(size: 17,weight: .bold))
                Spacer()
                if let sticker = current { SmallLabel(text: sticker.id, tint: tone) }
            }
            Stage(plan: p, index: studio.slot, background: studio.background, follower: studio.follower)
                .frame(maxWidth: .infinity, minHeight: 167, maxHeight: .infinity)
            Picker("试用底色", selection: $studio.background) {
                Text("浅色").tag(0); Text("深色").tag(1); Text("透明格").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            VStack(alignment: .leading, spacing: 5) {
                Text(current?.title ?? "保留 Mac 原指针").lineLimit(1).font(.system(size: 15, weight: .semibold))
                if let item = current {
                    Text("\(item.times.count) 帧  ·  \(String(format: "%.2g", item.seconds)) 秒  ·  \(item.tag)")
                        .font(.system(size:12)).foregroundColor(Palette.muted).lineLimit(1)
                } else { Text("这个状态不会显示跟随动图。").font(.system(size: 12)).foregroundColor(Palette.muted) }
                Text(p.role == "bear" ? "桌面上使用 Mac 原来的点击位置。" : "桌面保留原指针，\(p.label)随动图显示。")
                    .font(.system(size:12)).foregroundColor(tone).lineLimit(1).minimumScaleFactor(0.85)
            }
            HStack(spacing: 10) {
                Button { studio.choose(current == nil ? step.pick : "-") } label: {
                    Text(current == nil ? "恢复初选" : "保留原指针").frame(maxWidth: .infinity)
                }.buttonStyle(Pill())
                Button { studio.gallery = true } label: { Text("换表情 · \(studio.book.items.count)").frame(maxWidth: .infinity) }
                    .buttonStyle(Pill(tint: tone, selected: true))
            }
        }.padding(16).modifier(WhitePanel())
    }
}

struct Footer: View {
    @ObservedObject var studio: Studio
    var body: some View {
        let p = studio.plan
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(studio.book.title)  ·  \(p.label)  ·  \(p.size) pt").font(.system(size: 13,weight: .semibold))
                Text(studio.message).lineLimit(1).minimumScaleFactor(0.8).foregroundColor(Palette.muted).font(.system(size: 12)).help(studio.message)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Picker("识别模式",selection: $studio.fixed) {
                Text("自动切换").tag(false)
                Text("固定当前表情").tag(true)
            }.labelsHidden().frame(width: 127)
            Button("停止跟随") { studio.stop() }.buttonStyle(Pill()).disabled(!studio.active)
            Button("试用 15 秒") { studio.confirm(trial: true) }.buttonStyle(Pill()).disabled(studio.active || !studio.canEnable)
            Button(studio.active ? (studio.seconds == nil ? "更新跟随" : "继续使用") : "启用桌面跟随") { studio.confirm(trial: false) }
                .buttonStyle(Pill(tint: Palette.tone(p),solid: true))
                .disabled(!studio.canEnable || (studio.active && !studio.changed && studio.seconds == nil))
        }.padding(.horizontal,20).frame(height: 72).background(Color.white)
    }
}

struct HomeView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(studio: studio)
            Divider()
            VStack(spacing: 14) {
                PlanBar(studio: studio)
                GeometryReader { geo in
                    HStack(spacing: 16) {
                        StateGrid(studio: studio)
                        Inspector(studio: studio).frame(width: min(408,max(320,geo.size.width*0.345)))
                    }.frame(width: geo.size.width, height: geo.size.height)
                }
            }.padding(.horizontal,20).padding(.vertical,14).background(Palette.paper)
            Divider()
            Footer(studio: studio)
        }.foregroundColor(Palette.ink).tint(Palette.green).environment(\.colorScheme, .light)
        .frame(minWidth: 938, idealWidth: 1110, minHeight: 650, idealHeight: 760)
        .sheet(isPresented: $studio.gallery) { GalleryView(studio: studio) }
        .sheet(isPresented: $studio.importing) { ImportView(studio: studio) }
    }
}
