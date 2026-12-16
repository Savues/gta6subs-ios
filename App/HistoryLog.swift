import Foundation

/// 字幕历史：把每次识别到的字幕落成 JSONL，并维护「这句出现过几次」的计数。
///
/// - 文件：Documents/subtitle-history-YYYY-MM-DD.jsonl
/// - 计数：Documents/subtitle-history-counts.json（跨启动保留）
/// - 防抖：同一句 20 秒内重复上报只算一次
final class HistoryLog {
    static let shared = HistoryLog()

    private let io = DispatchQueue(label: "gs.history.io", qos: .utility)
    private let lock = NSLock()

    private var counts: [String: Int] = [:]
    private var lastSeen: [String: Double] = [:]
    private var dirty = false

    private var handle: FileHandle?
    /// 写盘一律放到后台，主线程只做内存操作
    private let ioQueue = DispatchQueue(label: "gs.history.io", qos: .utility)
    private var currentDay = ""
    private var timer: DispatchSourceTimer?

    private var enabled: Bool {
        UserDefaults.standard.object(forKey: "history.enabled") as? Bool ?? true
    }

    private var docs: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var countsURL: URL { docs.appendingPathComponent("subtitle-history-counts.json") }

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let isoFmt: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    init() {
        loadCounts()
        let t = DispatchSource.makeTimerSource(queue: io)
        t.schedule(deadline: .now() + 5, repeating: 5)
        t.setEventHandler { [weak self] in self?.flushCountsIfNeeded() }
        t.resume()
        timer = t
    }

    private static func key(_ pack: String, _ track: Int, _ cue: SubtitleCue) -> String {
        "\(pack)|\(track)|\(Int((cue.start * 10).rounded()))"
    }

    /// 记录一次显示，返回该句累计出现次数（含本次）。
    @discardableResult
    func record(pack: String, track: Int, cue: SubtitleCue, confidence: Double = 0,
                votes: Int = 0, rarity: Double = 0) -> Int {
        let body = cue.zh.isEmpty ? cue.src : cue.zh
        guard enabled, !body.isEmpty else { return 0 }

        let k = Self.key(pack, track, cue)
        let now = ProcessInfo.processInfo.systemUptime

        lock.lock()
        if let last = lastSeen[k], now - last < 20 {
            let c = counts[k] ?? 1
            lock.unlock()
            return c
        }
        lastSeen[k] = now
        if lastSeen.count > 4000 { lastSeen.removeAll(keepingCapacity: true) }
        let n = (counts[k] ?? 0) + 1
        counts[k] = n
        dirty = true
        lock.unlock()

        let date = Date()
        var obj: [String: Any] = [
            "ts": Self.isoFmt.string(from: date),
            "pack": pack,
            "track": track,
            "start": cue.start,
            "end": cue.end,
            "speaker": cue.speaker,
            "zh": cue.zh,
            "src": cue.src,
            "n": n,
            "conf": confidence,
            "v": votes,
            "rar": ((rarity * 10).rounded() / 10),
        ]
        obj["key"] = k

        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return n }
        let day = Self.dayFmt.string(from: date)
        io.async { [weak self] in self?.writeLine(data, day: day) }
        return n
    }

    /// 已出现次数（不记录）
    func count(pack: String, track: Int, cue: SubtitleCue) -> Int {
        let k = Self.key(pack, track, cue)
        lock.lock(); defer { lock.unlock() }
        return counts[k] ?? 0
    }

    /// 从历史文件尾部取最近 limit 条（跨天回溯），按时间正序返回
    func recent(limit: Int) -> [SubtitleLine] {
        guard limit > 0 else { return [] }
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: docs,
                                                  includingPropertiesForKeys: nil,
                                                  options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("subtitle-history-") && $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }

        var out: [SubtitleLine] = []
        for file in files {
            guard out.count < limit else { break }
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            let chunk: UInt64 = 128 * 1024
            let start = size > chunk ? size - chunk : 0
            try? handle.seek(toOffset: start)
            guard let data = try? handle.readToEnd(), let text = String(data: data, encoding: .utf8) else { continue }

            var lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            // 首行可能被截断，丢弃
            if start > 0, !lines.isEmpty { lines.removeFirst() }

            for raw in lines.reversed() {
                guard out.count < limit else { break }
                guard let d = raw.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                let zh = (obj["zh"] as? String) ?? ""
                let src = (obj["src"] as? String) ?? ""
                if zh.isEmpty && src.isEmpty { continue }
                let ts = (obj["ts"] as? String) ?? ""
                out.append(SubtitleLine(pack: (obj["pack"] as? String) ?? "",
                                        track: (obj["track"] as? Int) ?? 0,
                                        zh: zh,
                                        src: src,
                                        at: Self.isoFmt.date(from: ts) ?? Date(),
                                        count: (obj["n"] as? Int) ?? 1,
                                        restored: true))
            }
        }
        return out.reversed()
    }

    /// 某一段对话里，玩家实际听到过（被识别过）的句子起始时间
    func heardStarts(pack: String, track: Int, maxFiles: Int = 7) -> Set<Double> {
        var out: Set<Double> = []
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: docs,
                                                  includingPropertiesForKeys: nil,
                                                  options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("subtitle-history-") && $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .prefix(maxFiles)

        let trackNeedle = "\"track\":\(track)"
        let packNeedle = "\"pack\":\"\(pack)\""

        for file in files {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                guard line.contains(trackNeedle), line.contains(packNeedle) else { continue }
                guard let d = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let start = obj["start"] as? Double else { continue }
                out.insert((start * 10).rounded() / 10)
            }
        }
        return out
    }

    // MARK: - 文件

    private func writeLine(_ json: Data, day: String) {
        ioQueue.async { [weak self] in
            self?.writeLineSync(json, day: day)
        }
    }

    private func writeLineSync(_ json: Data, day: String) {
        if day != currentDay {
            handle?.closeFile()
            handle = nil
            currentDay = day
            let url = docs.appendingPathComponent("subtitle-history-\(day).jsonl")
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: url)
            try? handle?.seekToEnd()
        }
        guard let h = handle else { return }
        var data = json
        data.append(0x0A)
        try? h.write(contentsOf: data)
    }

    private func loadCounts() {
        guard let data = try? Data(contentsOf: countsURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Int] else { return }
        counts = obj
    }

    private func flushCountsIfNeeded() {
        lock.lock()
        guard dirty else { lock.unlock(); return }
        let snapshot = counts
        dirty = false
        lock.unlock()

        guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]) else { return }
        try? data.write(to: countsURL, options: .atomic)
    }
}
