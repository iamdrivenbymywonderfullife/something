import Foundation
import AppKit
import ImageIO

struct AssetError: LocalizedError {
    let detail: String
    var errorDescription: String? { detail }
}

@main
struct CheckArt {
    static func main() {
        do { try run() }
        catch { fputs("Media validation failed: \(error.localizedDescription)\n", stderr); exit(1) }
    }

    static func run() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let data = try Data(contentsOf: root.appendingPathComponent("catalog.json"))
        struct Art: Decodable { let id: String; let times: [Int]; let width, height: Int }
        struct Family: Decodable { let items: [Art] }
        let books = try JSONDecoder().decode([String:Family].self, from: data)
        var count = 0, frames = 0, biggest = 0
        for family in books.values {
            for a in family.items {
                try autoreleasepool {
                    let path = root.appendingPathComponent("Art/\(a.id).png")
                    guard let src = CGImageSourceCreateWithURL(path as CFURL, nil),
                          CGImageSourceGetCount(src) == a.times.count else { throw AssetError(detail: "Bad animation \(a.id)") }
                    let opts = [kCGImageSourceShouldCache: false] as CFDictionary
                    for i in a.times.indices {
                        guard let img = CGImageSourceCreateImageAtIndex(src, i, opts),
                              img.width == a.width, img.height == a.height,
                              img.alphaInfo != .none, a.times[i] > 0 else { throw AssetError(detail: "Bad frame \(a.id) / \(i)") }
                        frames += 1
                    }
                    biggest = max(biggest, a.times.count)
                    count += 1
                }
            }
        }
        for variant in ["orange", "candy"] {
            for n in 1...15 {
                let path = root.appendingPathComponent(String(format: "Tips/%@/%02d.png", variant, n))
                guard let mark = NSImage(contentsOf: path), mark.isValid else { throw AssetError(detail: "Missing marker") }
            }
        }
        guard count == 201, frames == 4054 else { throw AssetError(detail: "Incomplete catalog") }
        print("Apple ImageIO decoded \(count) APNGs, \(frames) frames (max \(biggest)), 30 pointer images")
    }
}
