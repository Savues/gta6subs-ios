import Foundation

/// 资源库定位：优先 Documents/Packs，其次 App bundle 内的 packs。
///
/// 这样把 2.2 GB 的指纹库放在可写的容器目录里，代码迭代只需装 ~7 MB 的瘦包。
enum PackLocator {
    struct LocatedPack {
        let id: String
        let dir: URL
        let source: String      // "Documents" / "Bundle"
    }

    static var documentsRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Packs", isDirectory: true)
    }

    static var bundleRoot: URL {
        Bundle.main.bundleURL.appendingPathComponent("packs", isDirectory: true)
    }

    /// 有序的候选根：Documents 优先
    static func roots() -> [(url: URL, source: String)] {
        let fm = FileManager.default
        var out: [(URL, String)] = []
        for candidate in [documentsRoot, documentsRoot.deletingLastPathComponent().appendingPathComponent("packs", isDirectory: true)] {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                out.append((candidate, "Documents"))
                break
            }
        }
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: bundleRoot.path, isDirectory: &isDir), isDir.boolValue {
            out.append((bundleRoot, "Bundle"))
        }
        return out
    }

    /// 合并后的资源库列表（同 id 以 Documents 为准）
    static func packs() -> [LocatedPack] {
        let fm = FileManager.default
        var seen = Set<String>()
        var out: [LocatedPack] = []
        for root in roots() {
            guard let list = try? fm.contentsOfDirectory(at: root.url,
                                                         includingPropertiesForKeys: nil,
                                                         options: [.skipsHiddenFiles]) else { continue }
            for dir in list.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { continue }
                let id = dir.lastPathComponent
                guard !seen.contains(id) else { continue }
                let fp = dir.appendingPathComponent("fp_index.bin")
                let db = dir.appendingPathComponent("subtitles.sqlite")
                guard fm.fileExists(atPath: fp.path), fm.fileExists(atPath: db.path) else { continue }

                // 只认 manifest 里 id 与文件夹名一致的目录，
                // 这样 npc.bak / 备份副本 之类不会被当成资源库
                let manifest = dir.appendingPathComponent("manifest.json")
                guard let data = try? Data(contentsOf: manifest),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let declared = obj["id"] as? String,
                      declared == id else {
                    continue
                }

                seen.insert(id)
                out.append(LocatedPack(id: id, dir: dir, source: root.source))
            }
        }
        // police 必须排最后：它不进入索引数组，lib_index 由“前面几个库”决定
        out.sort { a, b in
            let pa = a.id == "police" ? 1 : 0
            let pb = b.id == "police" ? 1 : 0
            if pa != pb { return pa < pb }
            return a.id < b.id
        }
        return out
    }

    /// 给设置页看的一行摘要
    static func summary() -> String {
        let roots = roots()
        guard !roots.isEmpty else { return "未找到资源目录" }
        let packs = packs()
        let docs = packs.filter { $0.source == "Documents" }.map(\.id)
        let bundle = packs.filter { $0.source == "Bundle" }.map(\.id)
        var parts: [String] = []
        if !docs.isEmpty { parts.append("容器内: " + docs.joined(separator: ",")) }
        if !bundle.isEmpty { parts.append("包内: " + bundle.joined(separator: ",")) }
        return parts.joined(separator: " · ")
    }
}
