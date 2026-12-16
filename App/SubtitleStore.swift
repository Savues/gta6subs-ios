import Foundation
import SQLite3

struct SubtitleCue {
    let start: Double
    let end: Double
    let zh: String
    let src: String
    let speaker: String
}

final class PackDatabase {
    let packId: String
    private var db: OpaquePointer?
    private let usesCanon: Bool

    init?(packId: String, path: String) {
        self.packId = packId
        // FULLMUTEX：同一连接可被多线程串行访问，避免 configure 关连接时 step 线程仍在查询
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            return nil
        }
        usesCanon = PackDatabase.columnExists(db: db, table: "tracks", column: "canon_id")
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    private static func columnExists(db: OpaquePointer?, table: String, column: String) -> Bool {
        guard let db else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "pragma table_info(\(table))", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let c = sqlite3_column_text(stmt, 1) {
                if String(cString: c) == column { return true }
            }
        }
        return false
    }

    func title(forTrack n: Int) -> String {
        guard let db else { return "" }
        let sql = usesCanon
            ? "select coalesce(station_zh,'') from tracks where n=?"
            : "select coalesce(station_zh,'') || ' · ' || coalesce(title,'') from tracks where n=?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return "" }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(n))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return "" }
        if let c = sqlite3_column_text(stmt, 0) {
            return String(cString: c)
        }
        return ""
    }

    func trackCount() -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "select max(n) from tracks", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    /// 频道名 / 歌手名（radio 是频道，music 是艺人）
    func stationEn(forTrack n: Int) -> String {
        guard let db else { return "" }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "select coalesce(station_en,'') from tracks where n=?", -1, &stmt, nil) == SQLITE_OK else { return "" }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(n))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return "" }
        guard let c = sqlite3_column_text(stmt, 0) else { return "" }
        return String(cString: c)
    }

    func cues(forTrack n: Int) -> [SubtitleCue] {
        guard let db else { return [] }
        let sql: String
        if usesCanon {
            sql = """
            select c.a, c.b, coalesce(c.zh,''), coalesce(c.src,''), coalesce(c.speaker,'')
            from cue c join tracks t on t.canon_id = c.canon_id
            where t.n = ? order by c.a
            """
        } else {
            sql = """
            select a, b, coalesce(zh,''), coalesce(src,''), coalesce(speaker,'')
            from cue where n = ? order by a
            """
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(n))
        var out: [SubtitleCue] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let a = sqlite3_column_double(stmt, 0)
            let b = sqlite3_column_double(stmt, 1)
            let zh = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let src = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
            let spk = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""
            out.append(SubtitleCue(start: a, end: b, zh: zh, src: src, speaker: spk))
        }
        return out
    }
}

/// 一句话在时间轴上的邻域：上一句 / 当前 / 下一句
struct CueWindow {
    var prev: SubtitleCue?
    var current: SubtitleCue?
    var next: SubtitleCue?
    var index: Int = -1
}

final class SubtitleStore {
    /// configure() 会重建连接，而 step() 在后台线程查询，必须串行化
    private let lock = NSRecursiveLock()
    /// (pack#track) → 频道名/歌手名，避免每帧查库
    private var stationCache: [String: String] = [:]
    private var databases: [String: PackDatabase] = [:]
    /// (packId#track) -> 全句表，LRU 12
    private var cueCache: [String: [SubtitleCue]] = [:]
    private var cacheOrder: [String] = []

    func configure(packs: [EnginePack]) {
        lock.lock(); defer { lock.unlock() }
        databases.removeAll()
        for pack in packs {
            if let db = PackDatabase(packId: pack.id, path: pack.subtitles.path) {
                databases[pack.id] = db
            }
        }
        cueCache.removeAll()
        cacheOrder.removeAll()
    }

    private func cues(packId: String, track: Int) -> [SubtitleCue] {
        let k = "\(packId)#\(track)"
        if let hit = cueCache[k] {
            if let i = cacheOrder.firstIndex(of: k) {
                cacheOrder.remove(at: i)
                cacheOrder.append(k)
            }
            return hit
        }
        guard let db = databases[packId] else { return [] }
        let list = db.cues(forTrack: track)
        cueCache[k] = list
        cacheOrder.append(k)
        if cacheOrder.count > 12 {
            let old = cacheOrder.removeFirst()
            cueCache.removeValue(forKey: old)
        }
        return list
    }

    func title(packId: String, track: Int) -> String {
        lock.lock(); defer { lock.unlock() }
        guard let db = databases[packId] else { return packId }
        if packId == "police" { return "警察无线电" }
        return db.title(forTrack: track)
    }

    /// 随机取一整段对话（一个 track 的全部 cue，按时序），演示模式用
    func randomConversation()
        -> (pack: String, track: Int, title: String, cues: [SubtitleCue])? {
        lock.lock(); defer { lock.unlock() }

        let available = Set(databases.keys)
        guard !available.isEmpty else { return nil }

        // 加权：NPC 对话最多，警频固定占三成，其余电台/音乐少量穿插
        let weighted: [(String, Double)] = [
            ("npc", 0.42), ("police", 0.32), ("radio", 0.16), ("music", 0.10)
        ]
        var candidates: [String] = []
        for (id, w) in weighted where available.contains(id) {
            candidates.append(contentsOf: Array(repeating: id, count: max(1, Int(w * 100))))
        }
        // 权重里没有的库（比如只装了部分资源）也补进来
        for id in available where !weighted.contains(where: { $0.0 == id }) {
            candidates.append(id)
        }
        guard !candidates.isEmpty else { return nil }

        for _ in 0..<20 {
            guard let pack = candidates.randomElement(), let db = databases[pack] else { continue }
            // 警频是短报文：单句也算一段，时长门槛放低
            let bounds: (minC: Int, maxC: Int, minD: Double, maxD: Double) =
                pack == "police" ? (1, 6, 1.2, 20) : (3, 14, 4, 45)

            let maxN = db.trackCount()
            guard maxN > 0 else { continue }
            let track = Int.random(in: 1...maxN)
            let all = db.cues(forTrack: track).filter { !($0.zh.isEmpty && $0.src.isEmpty) }
            guard all.count >= bounds.minC, all.count <= bounds.maxC else { continue }
            guard let first = all.first, let last = all.last else { continue }
            let span = last.end - first.start
            guard span >= bounds.minD, span <= bounds.maxD else { continue }
            return (pack, track, db.title(forTrack: track), all)
        }
        return nil
    }

    /// 从已加载的字幕库里随机抽一条真实字幕（演示模式用）
    func randomLine() -> (pack: String, track: Int, title: String, cue: SubtitleCue)? {
        lock.lock(); defer { lock.unlock() }
        let ids = Array(databases.keys)
        guard !ids.isEmpty else { return nil }
        for _ in 0..<10 {
            guard let pack = ids.randomElement(), let db = databases[pack] else { continue }
            let maxN = db.trackCount()
            guard maxN > 0 else { continue }
            let track = Int.random(in: 1...maxN)
            guard let cue = db.cues(forTrack: track).randomElement() else { continue }
            if cue.zh.isEmpty && cue.src.isEmpty { continue }
            return (pack, track, db.title(forTrack: track), cue)
        }
        return nil
    }

    /// 统一的分组标签：npc 用话题，radio 用频道，music 用歌手
    func groupLabel(packId: String, track: Int) -> String? {
        // npc 话题来自 conversations.bin，不碰 SQLite，也不需要锁
        if packId == "npc" {
            return ConversationCatalog.shared.shortTopic(track: track)
        }
        // radio/music 要查库：主线程用 try，拿不到就不显示，绝不等
        guard lock.try() else { return nil }
        defer { lock.unlock() }
        switch packId {
        case "npc":
            return ConversationCatalog.shared.shortTopic(track: track)
        case "radio", "music":
            let key = "\(packId)#\(track)"
            if let hit = stationCache[key] { return hit.isEmpty ? nil : hit }
            guard let db = databases[packId] else { return nil }
            let s = db.stationEn(forTrack: track).trimmingCharacters(in: .whitespacesAndNewlines)
            if stationCache.count > 400 { stationCache.removeAll(keepingCapacity: true) }
            stationCache[key] = s
            return s.isEmpty ? nil : s
        default:
            return nil
        }
    }

    /// 取整段对话的全部分句（历史详情用）
    func allCues(packId: String, track: Int) -> [SubtitleCue] {
        lock.lock(); defer { lock.unlock() }
        return cues(packId: packId, track: track)
    }

    func cue(packId: String, track: Int, position: Double) -> SubtitleCue? {
        window(packId: packId, track: track, position: position).current
    }

    /// 当前句 + 前后各一句，用于三行字幕
    func window(packId: String, track: Int, position: Double) -> CueWindow {
        lock.lock(); defer { lock.unlock() }
        let list = cues(packId: packId, track: track)
        guard !list.isEmpty else { return CueWindow() }
        var idx = -1
        for (i, cue) in list.enumerated() {
            if position >= cue.start - 0.35 && position <= cue.end + 0.60 { idx = i; break }
        }
        guard idx >= 0 else { return CueWindow() }
        return CueWindow(prev: idx > 0 ? list[idx - 1] : nil,
                         current: list[idx],
                         next: idx + 1 < list.count ? list[idx + 1] : nil,
                         index: idx)
    }
}
