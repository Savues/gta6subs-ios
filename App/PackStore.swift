import Foundation

struct PackSummary: Identifiable {
    let id: String
    let format: String
    let tracks: Int
    let cues: Int
    let bytes: Int64
    let files: [String]
    /// "Documents" = 容器内（可拖入，迭代不用重打包）；"Bundle" = 安装包内置
    let source: String

    var sizeText: String {
        let gb = Double(bytes) / 1024.0 / 1024.0 / 1024.0
        if gb >= 1.0 { return String(format: "%.2f GB", gb) }
        let mb = Double(bytes) / 1024.0 / 1024.0
        return String(format: "%.1f MB", mb)
    }
}

final class PackStore: ObservableObject {
    @Published var packs: [PackSummary] = []
    @Published var rootPath: String = ""
    @Published var lastError: String = ""
    @Published var scanned: Bool = false

    func reload() {
        let fm = FileManager.default
        rootPath = PackLocator.documentsRoot.path

        var found: [PackSummary] = []
        for located in PackLocator.packs() {
            let files = ((try? fm.contentsOfDirectory(atPath: located.dir.path)) ?? []).sorted()
            var format = ""
            var tracks = 0
            var cues = 0
            let manifest = located.dir.appendingPathComponent("manifest.json")
            if let data = try? Data(contentsOf: manifest),
               let obj = try? JSONSerialization.jsonObject(with: data, options: []),
               let dict = obj as? [String: Any] {
                format = (dict["format"] as? String) ?? ""
                tracks = (dict["tracks"] as? Int) ?? 0
                cues = (dict["cues"] as? Int) ?? 0
            }
            var total: Int64 = 0
            for f in files {
                let p = located.dir.appendingPathComponent(f)
                if let attrs = try? fm.attributesOfItem(atPath: p.path),
                   let sz = attrs[FileAttributeKey.size] as? NSNumber {
                    total += sz.int64Value
                }
            }
            found.append(PackSummary(id: located.id,
                                     format: format,
                                     tracks: tracks,
                                     cues: cues,
                                     bytes: total,
                                     files: files,
                                     source: located.source))
        }

        packs = found.sorted { $0.id < $1.id }
        lastError = found.isEmpty ? "未找到资源库（Documents/Packs 或包内 packs）" : ""
        scanned = true
    }

    var summary: String { PackLocator.summary() }
}
