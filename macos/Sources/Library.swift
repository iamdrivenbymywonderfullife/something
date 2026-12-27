import Foundation

enum StudioError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

struct Sticker: Codable, Identifiable {
    let id, title, terms, tag, source, page: String
    let width, height: Int
    let words: Bool
    let times: [Int]
    var seconds: Double { Double(times.reduce(0,+)) / 1000 }
}

struct Slot: Codable, Identifiable {
    let id: Int
    let name, original, pick: String
    let options: [String]
    let hot: [Int]
    var number: String { String(format: "%02d", id + 1) }
}

struct Book: Codable {
    let title, role: String
    let items: [Sticker]
    let steps: [Slot]
    var initial: Plan { Plan(role: role, style: role == "bear" ? "bear" : "orange", size: 95, picks: steps.map(\.pick)) }
    // Version 1.0 used the first twelve slots. Append defaults only for a complete legacy plan.
    func migrated(_ original: Plan) -> Plan? {
        var plan = original
        if plan.picks.count == 12 {
            plan.picks += steps.dropFirst(12).map(\.pick)
        }
        return accepts(plan) ? plan : nil
    }
    func accepts(_ p: Plan) -> Bool {
        let valid = Set(items.map(\.id)).union(["-"])
        return p.role == role && (role == "bear" ? p.style == "bear" : ["orange", "candy"].contains(p.style))
            && (32...128).contains(p.size) && p.picks.count == steps.count && p.picks.allSatisfy(valid.contains)
    }
}

struct Plan: Codable, Equatable {
    var role, style: String
    var size: Int
    var picks: [String]
    var count: Int { picks.filter { $0 != "-" }.count }
    var label: String { style == "bear" ? "Mac 原指针" : style == "orange" ? "小橘叶" : "棒棒糖" }
    var link: String {
        let shape = role == "bear" ? "" : "&style=" + style
        return "https://iamdrivenbymywonderfullife.github.io/something/\(role)/?set=" + picks.joined(separator: ",") + shape + "&px=\(size)"
    }
}

struct Shelf: Codable {
    var current: String
    var bear, lulu: Plan
    subscript(_ key: String) -> Plan {
        get { key == "lulu" ? lulu : bear }
        set { if key == "lulu" { lulu = newValue } else { bear = newValue } }
    }
}

final class Library {
    let root: URL
    let books: [String: Book]
    let byID: [String: Sticker]
    static let defaultsKey = "pointer.plans.v1"

    init(root: URL) throws {
        self.root = root
        let data = try Data(contentsOf: root.appendingPathComponent("catalog.json"))
        let catalog = try JSONDecoder().decode([String:Book].self, from: data)
        var index: [String:Sticker] = [:]
        for (role, count) in [("bear", 88), ("lulu", 113)] {
            guard let book = catalog[role], book.role == role, book.steps.count == 15,
                  book.items.count == count, book.accepts(book.initial),
                  book.steps.enumerated().allSatisfy({ $0.offset == $0.element.id && $0.element.hot.count == 2 }) else {
                throw StudioError.invalid("套装清单不完整，请重新解压应用。")
            }
            for item in book.items {
                let pattern = (role == "bear" ? "^B" : "^L") + "[0-9]{3}$"
                guard index[item.id] == nil, item.id.range(of: pattern, options: .regularExpression) != nil,
                      item.times.count > 1, item.times.allSatisfy({ $0 > 0 }),
                      (1...1024).contains(item.width), (1...1024).contains(item.height) else {
                    throw StudioError.invalid("动图清单有误。")
                }
                index[item.id] = item
            }
        }
        books = catalog
        byID = index
    }

    func restore(from data: Data?) -> Shelf {
        var shelf = Shelf(current: "bear", bear: books["bear"]!.initial, lulu: books["lulu"]!.initial)
        guard let data = data, data.count < 32768, let saved = try? JSONDecoder().decode(Shelf.self, from: data) else { return shelf }
        if saved.current == "lulu" { shelf.current = "lulu" }
        for role in ["bear", "lulu"] {
            if let plan = books[role]?.migrated(saved[role]) { shelf[role] = plan }
        }
        return shelf
    }

    // Parse locally. A pasted address never makes a network request or launches another app.
    func parse(_ raw: String) throws -> Plan {
        guard raw.utf8.count <= 32768 else { throw StudioError.invalid("方案过长，请只粘贴选图链接或清单。") }
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let bad = StudioError.invalid("请检查套装、15 个动图编号和尺寸。自嘲熊与噜噜不能混用。")
        var plan: Plan
        if let text = input.split(whereSeparator: { $0.isWhitespace }).first(where: { $0.hasPrefix("https://") || $0.hasPrefix("http://") }) {
            guard let parts = URLComponents(string: String(text)), let role = parts.path.split(separator: "/").last,
                  let book = books[String(role)] else { throw bad }
            let query = parts.queryItems ?? []
            func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
            guard let set = value("set") else { throw StudioError.invalid("这是普通网页链接。请在「分享导出」里复制方案链接。") }
            plan = book.initial
            plan.picks = set.uppercased().components(separatedBy: ",")
            if let style = value("style") { plan.style = style }
            if let size = value("px") { guard let n = Int(size) else { throw bad }; plan.size = n }
        } else {
            let isLulu = input.contains("水豚噜噜") || input.range(of: #"\bL\d{3}\b"#, options: .regularExpression) != nil
            plan = books[isLulu ? "lulu" : "bear"]!.initial
            if input.contains("棒棒糖") { plan.style = "candy" }
            var found: Set<Int> = []
            for line in input.components(separatedBy: .newlines) {
                let fields = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                if fields.first == "预览尺寸", fields.count >= 2 {
                    guard let n = Int(fields[1]) else { throw bad }
                    plan.size = n
                }
                guard let label = fields.first, label.count == 2, let i = Int(label) else { continue }
                guard fields.count >= 3, plan.picks.indices.contains(i-1) else { throw bad }
                guard found.insert(i).inserted else { throw StudioError.invalid("清单里有重复状态。") }
                plan.picks[i-1] = fields[2] == "保留原样" ? "-" : fields[2]
            }
            guard found == Set(1...plan.picks.count) || found == Set(1...12) else {
                throw StudioError.invalid("请粘贴完整的 15 项清单、旧版 12 项清单或网页方案链接。")
            }
        }
        guard let result = books[plan.role]?.migrated(plan) else { throw bad }
        return result
    }

    func report(_ p: Plan) -> String {
        let book = books[p.role]!
        var lines = ["\(book.title) · \(p.label) · 鼠标指针审核清单"]
        for slot in book.steps {
            let id = p.picks[slot.id]
            let selected = byID[id].map { id + " " + $0.title } ?? "保留原样"
            lines.append("\(slot.number) \(slot.name)　\(selected)")
        }
        lines.append("预览尺寸 \(p.size) 页面像素。")
        lines.append(p.link)
        return lines.joined(separator: "\n")
    }
}
