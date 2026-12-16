import Foundation
import UIKit
import SwiftUI
import SQLite3
import Combine

struct EnginePack {
    let id: String
    let dir: URL
    let fpIndex: URL
    let subtitles: URL
}

struct EngineViewState {
    var running: Bool = false
    var statusText: String = "未启动"
    var stateLabel: String = "未启动"
    var packName: String = ""
    var packId: String = ""
    var trackName: String = ""
    var subtitle: String = ""
    var sourceText: String = ""
    /// 当前这句累计出现过几次（>=2 时界面提示「重播」）
    var repeatCount: Int = 0
    // 后台域（电台/音乐），用于与警频/NPC 同屏双行显示
    var secondaryPackId: String = ""
    var secondaryTrackName: String = ""
    var secondarySubtitle: String = ""
    var secondarySourceText: String = ""
    var secondaryRepeat: Int = 0
    var levelDb: Double = -100
    var confidence: Double = 0
    var position: Double = 0
    var cueCount: Int = 0

    var hasSecondary: Bool { !secondarySubtitle.isEmpty }
}

final class EngineCore: ObservableObject {
    @Published private(set) var view = EngineViewState()
    /// 最近识别到的字幕（供滚动历史和全屏使用）
    @Published private(set) var lines: [SubtitleLine] = []
    /// 演示模式：不开游戏也能验证界面
    @Published var demoMode = false

    private var indexHandles: [UnsafeMutableRawPointer] = []
    private var session: UnsafeMutableRawPointer?
    private var packs: [EnginePack] = []
    private var sampleRate: Int32 = 48000
    private var channels: Int32 = 1
    private let capture = AudioCapture()
    private let subtitles = SubtitleStore()
    private var lastPrimaryKey = ""
    private var lastSecondaryKey = ""
    private var lastPrimaryRepeat = 0
    private var lastLineKey = ""
    private var lastSecondaryRepeat = 0
    private var timer: Timer?
    private let stepQueue = DispatchQueue(label: "gs.step", qos: .userInitiated)
    private let sessionQueue = DispatchQueue(label: "gs.session", qos: .userInitiated)
    /// 引擎日志写盘专用队列，避免主线程卡在文件 IO
    private let logQueue = DispatchQueue(label: "gs.enginelog", qos: .utility)
    private let watchQueue = DispatchQueue(label: "gs.watchdog", qos: .utility)
    private let sessionLock = NSLock()
    private var stepStartedAt: TimeInterval = 0
    /// 主线程当前执行到哪一步（卡死时由看门狗报出来）
    private var mainPhase = "idle"
    private var stepStallLogged = false
    private var buildingSession = false
    // 主线程心跳：后台每秒检查，主线程卡住 >2s 就记日志
    private var mainWatchdog: DispatchSourceTimer?
    private var mainTickAt: TimeInterval = 0
    private var mainStallPending = false
    private var stepInFlight = false
    private var lastLevelDb: Double = -100

    deinit {
        stop()
    }

    // MARK: - discovery

    func discoverPacks() -> [EnginePack] {
        PackLocator.packs().map { located in
            EnginePack(id: located.id,
                       dir: located.dir,
                       fpIndex: located.dir.appendingPathComponent("fp_index.bin"),
                       subtitles: located.dir.appendingPathComponent("subtitles.sqlite"))
        }
    }

    // MARK: - sqlite durations

    func readDurations(_ path: URL) -> [Double] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            return []
        }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "select n, duration from tracks", -1, &stmt, nil) == SQLITE_OK,
              let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var map: [Int64: Double] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let n = sqlite3_column_int64(stmt, 0)
            let d = sqlite3_column_double(stmt, 1)
            if n >= 1 { map[n] = d }
        }
        guard let maxN = map.keys.max(), maxN > 0 else { return [] }
        var arr = [Double](repeating: 0, count: Int(maxN))
        for (n, d) in map {
            let idx = Int(n) - 1
            if idx >= 0 && idx < arr.count { arr[idx] = d }
        }
        return arr
    }

    // MARK: - lifecycle

    func start() {
        stop()
        view = EngineViewState()
        view.statusText = "正在加载资源库…"
        view.running = true

        packs = discoverPacks()
        guard !packs.isEmpty else {
            view.statusText = "安装包内没有可用资源库"
            view.running = false
            return
        }
        subtitles.configure(packs: packs)

        capture.onReady = { [weak self] rate, ch in
            guard let self, !self.buildingSession else { return }
            self.buildingSession = true
            // 建会话要 mmap 索引 + 打开 SQLite（含 233MB 警频库），不能放主线程
            sessionQueue.async {
                self.buildSession(sampleRate: rate, channels: ch)
                self.buildingSession = false
            }
        }
        capture.onFrames = { [weak self] samples, frames in
            guard let self, let sess = self.session else { return }
            if frames > 0 { self.restartStreak = 0; self.audioStalled = false }
            samples.withUnsafeBufferPointer { buf in
                gs_session_push_interleaved_float(sess, buf.baseAddress, Int32(frames))
            }
        }
        capture.onError = { [weak self] message in
            DispatchQueue.main.async {
                guard let self else { return }
                self.appendAppLog("采集事件：\(message)")
                if !message.hasPrefix("采集已启动") { self.view.statusText = message }
            }
        }
        ConversationCatalog.shared.preload()
        usingMic = true
        mainTickAt = Date().timeIntervalSince1970
        startMainWatchdog()
        UIApplication.shared.isIdleTimerDisabled = true
        // 从后台/锁屏回来时，音频会话通常已经失效，立即重建而不是等 25 秒
        if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil, queue: .main) { [weak self] _ in
                guard let self, self.usingMic, self.view.running else { return }
                self.deadAudioSince = 0
                self.appendAppLog("回到前台 → 重建采集")
                self.capture.restart(reason: "回到前台")
                if let s = self.session { self.stepQueue.async { self.sessionLock.lock(); gs_session_reset(s); self.sessionLock.unlock() } }
            }
        }
        capture.start()

        restartTimer()
    }

    /// 不启动识别也能查库（历史详情用）
    func preparePacks() {
        if packs.isEmpty {
            packs = discoverPacks()
            subtitles.configure(packs: packs)
        }
    }

    /// 按 pack + track 取整段对话
    func conversation(pack: String, track: Int) -> (title: String, cues: [SubtitleCue])? {
        guard !pack.isEmpty, track > 0 else { return nil }
        preparePacks()
        let list = subtitles.allCues(packId: pack, track: track)
        guard !list.isEmpty else { return nil }
        return (subtitles.title(packId: pack, track: track), list)
    }

    func groupLabel(pack: String, track: Int) -> String? {
        subtitles.groupLabel(packId: pack, track: track)
    }

    // MARK: - 自动校准

    @Published var calibrating = false
    @Published var calibrateNote = ""
    private var calibSamples: [Double] = []
    private var calibTimer: Timer?
    private var calibStart: TimeInterval = 0
    private var calibSeconds: Double = 8

    /// 采 8 秒环境声，推噪声底与人声响度，反推静音阈值和增益
    func startCalibration(seconds: Double = 8) {
        guard view.running else { calibrateNote = "请先开始监听再校准"; return }
        calibSamples.removeAll()
        calibSeconds = seconds
        calibStart = Date().timeIntervalSince1970
        calibrating = true
        calibrateNote = "校准中…请让游戏声音正常播放（可说话）"
        calibTimer?.invalidate()
        calibTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.calibSamples.append(self.view.levelDb)
            let elapsed = Date().timeIntervalSince1970 - self.calibStart
            if elapsed >= self.calibSeconds {
                self.finishCalibration()
            } else {
                self.calibrateNote = String(format: "校准中… %.0f / %.0f 秒", elapsed, self.calibSeconds)
            }
        }
    }

    private func finishCalibration() {
        calibTimer?.invalidate()
        calibTimer = nil
        calibrating = false

        let sorted = calibSamples.sorted()
        guard sorted.count >= 15 else { calibrateNote = "采样不足，请重试"; return }

        let noise = sorted[Int(Double(sorted.count) * 0.20)]
        let speech = sorted[Int(Double(sorted.count) * 0.90)]
        let spread = speech - noise

        // 静音阈值：噪声底 + 6dB（最低 -90，最高 -50）
        let newSilence = min(-50.0, max(-90.0, (noise + 6).rounded()))
        // 增益：人声低于 -30dB 时按差值放大，最多到 6.0
        let oldGain = RecognitionSettings.micGain
        var newGain = oldGain
        if speech < -33 {
            newGain = min(6.0, max(0.5, oldGain * pow(10, (-30 - speech) / 20)))
        }
        if spread < 8 {
            calibrateNote = String(format: "环境太吵或声音太小（噪声 %.0f，人声 %.0f），结果可能不稳", noise, speech)
        }

        RecognitionSettings.silenceDb = newSilence
        RecognitionSettings.micGain = (newGain * 10).rounded() / 10
        applyTuningNow()

        let base = String(format: "噪声 %.0f / 人声 %.0f dB → 阈值 %.0f dB、增益 %.1f",
                          noise, speech, newSilence, newGain)
        calibrateNote = calibrateNote.isEmpty ? "完成：" + base : base + "（" + calibrateNote + "）"
    }

    /// 这一段里玩家实际听到过哪些句子
    func heardStarts(pack: String, track: Int) -> Set<Double> {
        HistoryLog.shared.heardStarts(pack: pack, track: track)
    }

    /// 启动时把最近的历史记录铺进列表（标记 restored，不参与警灯/计数）
    func restoreRecent(limit: Int) {
        guard lines.isEmpty, limit > 0 else { return }
        preparePacks()
        let alive = Set(packs.map(\.id))
        // 丢弃已经不存在的资源库（例如删掉的 npc.bak），否则会把旧包名带回界面
        let old = HistoryLog.shared.recent(limit: limit).filter { alive.contains($0.pack) }
        if !old.isEmpty { lines = old }
    }

    /// 低于该置信度（%）的字幕不显示、不记录；0 表示不过滤
    static var minConfidence: Double {
        UserDefaults.standard.object(forKey: "min.confidence") as? Double ?? 0
    }

    private func appendLine(pack: String, track: Int, zh: String, src: String, count: Int, conf: Double = 0, votes: Int = 0, rarity: Double = 0) {
        mainPhase = "appendLine:\(pack)"
        if Self.minConfidence > 0, conf > 0, conf * 100 < Self.minConfidence { return }
        // 分组标签在生成时算一次，渲染时直接用（groupLabel 要拿锁，不能每帧调）
        let group = subtitles.groupLabel(packId: pack, track: track)
        lines.append(SubtitleLine(pack: pack, track: track, zh: zh, src: src, at: Date(),
                                  count: count, conf: conf, votes: votes, rarity: rarity, group: group))
        if lines.count > 200 { lines.removeFirst(lines.count - 200) }
    }

    // MARK: - 引擎日志落盘

    private var engineLogTimer: Timer?
    private var deadAudioSince: TimeInterval = 0
    private var restartStreak = 0
    @Published var audioStalled = false
    private var lastLossLogAt: TimeInterval = 0
    private var lostSince: TimeInterval = 0
    /// 只有持续丢失超过 2.5 秒才弹横幅；段与段之间的短暂掉锁是正常的
    @Published var showLossBanner = false
    private var activeObserver: NSObjectProtocol?
    /// 当前是否为麦克风采集模式（串流模式不走看门狗）
    private var usingMic = false

    private var logFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return docs.appendingPathComponent("engine-\(f.string(from: Date())).log")
    }

    private func startEngineLog() {
        engineLogTimer?.invalidate()
        engineLogTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.flushEngineLog()
        }
        flushEngineLog()
    }

    /// 写一条 App 侧事件到同一个日志文件（与引擎诊断交错，便于对齐时间）
    func appendAppLog(_ message: String) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        // 交给 logQueue，主线程不做文件 IO
        writeLog("===\(fmt.string(from: Date())) ===\n[app] \(message)\n")
    }

    /// 把 C++ 内部状态机与日志行写到 Documents，方便外部排查
    /// debug_report 与 step 共用同一个 session，必须串行在同一队列上
    private func flushEngineLog() {
        guard let sess = session else { return }
        // 放到日志队列，不再占用 stepQueue（之前 step 排在它后面会显示“卡住”）
        logQueue.async { [weak self] in
            self?.doFlushLog(sess)
        }
    }

    private func doFlushLog(_ sess: UnsafeMutableRawPointer) {
        var buf = [CChar](repeating: 0, count: 32768)
        sessionLock.lock()
        let n = gs_session_debug_report(sess, &buf, Int32(buf.count))
        sessionLock.unlock()
        guard n > 0 else { return }
        let text = buf.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        guard !text.isEmpty else { return }
        let ts = DateFormatter()
        ts.dateFormat = "HH:mm:ss"
        let stamped = "=== \(ts.string(from: Date())) ===\n" + text

        let url = logFileURL
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber, size.intValue > 800_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            try? h.seekToEnd()
            try? h.write(contentsOf: Data(stamped.utf8))
            try? h.close()
        }
    }

    // MARK: - 演示模式

    private var demoTimer: Timer?
    private var demoCounts: [String: Int] = [:]
    private var demoQueue: [SubtitleCue] = []
    private var demoPack = ""
    private var demoTitle = ""
    private var demoTrack = 0
    private var demoNextAt: TimeInterval = 0
    /// 进入演示前的字幕快照，退出时还原
    private var preDemoLines: [SubtitleLine] = []

    private static let demoScript: [(pack: String, title: String, zh: String, src: String)] = [
        ("police", "警用无线电 · 调度", "所有单位注意，东区发生一起武装抢劫，嫌疑人正驾车逃离。",
         "All units, we have an armed robbery in progress on the east side, suspect fleeing in a vehicle."),
        ("police", "警用无线电 · 巡逻车", "收到，我们三分钟内到达现场。",
         "Copy that, we'll be on scene in three minutes."),
        ("npc", "NPC 闲聊 · 街头", "我一摘下毕业帽，那些贷款就会把我按弯了腰，",
         "And the second I take off that graduation cap, they gonna bend me over"),
        ("npc", "NPC 闲聊 · 街头", "开始狠狠地干我。",
         "and start pounding."),
        ("npc", "NPC 闲聊 · 街头", "你那百分之二十的年利率就老实排队等着吧。",
         "Your twenty percent APR is just gonna have to get in line."),
        ("radio", "罪恶城之声 · 新闻", "市长今天宣布，海滨大道的改造工程将提前完工。",
         "The mayor announced today that the Ocean Drive renovation will finish ahead of schedule."),
        ("radio", "罪恶城之声 · 新闻", "但反对者指出，预算已经超支了三分之一。",
         "But critics point out the budget has already overrun by a third."),
        ("music", "电台音乐 · 正在播放", "（歌词）霓虹在雨里融化，我们还在开。",
         "(lyrics) Neon melting in the rain, we're still driving."),
        ("npc", "NPC 闲聊 · 海滩", "这地方以前可不是这样，我小时候全是小旅馆。",
         "This place wasn't like this before. When I was a kid it was all motels."),
        ("police", "警用无线电 · 调度", "所有单位注意，东区发生一起武装抢劫，嫌疑人正驾车逃离。",
         "All units, we have an armed robbery in progress on the east side, suspect fleeing in a vehicle."),
        ("npc", "NPC 闲聊 · 便利店", "你听说了吗？昨天那边又停电了。",
         "You hear about that? Power went out over there again yesterday."),
        ("radio", "电台音乐 · 正在播放", "（歌词）把这城市点燃，别管明天。",
         "(lyrics) Set this city on fire, forget tomorrow."),
    ]

    func startDemo() {
        stop()
        preDemoLines = lines          // 先存现场
        demoMode = true
        demoCounts.removeAll()
        demoQueue.removeAll()
        demoNextAt = 0
        lines.removeAll()
        view = EngineViewState()
        view.running = true
        view.stateLabel = "已锁定"
        view.statusText = "演示模式（不采集音频）"
        view.levelDb = -32
        view.confidence = 0.92

        if packs.isEmpty {
            packs = discoverPacks()
            subtitles.configure(packs: packs)
        }

        demoTimer?.invalidate()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.tickDemo()
        }
        tickDemo()
    }

    func stopDemo() {
        demoTimer?.invalidate()
        demoTimer = nil
        demoMode = false
        demoQueue.removeAll()
        demoCounts.removeAll()
        demoNextAt = 0
        lastLineKey = ""

        // 还原演示前的字幕；如果本来就没有，就从历史文件铺最近 60 条
        if preDemoLines.isEmpty {
            lines.removeAll()
            let back = HistoryLog.shared.recent(limit: 60)
            if !back.isEmpty { lines = back }
        } else {
            lines = preDemoLines
        }
        preDemoLines.removeAll()

        view = EngineViewState()
        view.running = false
        view.stateLabel = "未启动"
        view.statusText = "演示已停止"

        // 退出演示后立即恢复收音：App 的默认状态就是"一直在听"
        let autoMic = UserDefaults.standard.object(forKey: "auto.mic") as? Bool ?? true
        if autoMic {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, !self.view.running else { return }
                self.start()
            }
        }
    }

    /// 一段一段地播：随机取一个 track 的全部 cue，按真实时长逐句吐出，
    /// 播完停顿 1.5 秒再换下一段（像真的在听对话）
    private func tickDemo() {
        let now = Date().timeIntervalSince1970
        guard now >= demoNextAt else { return }

        if demoQueue.isEmpty {
            if let c = subtitles.randomConversation() {
                demoPack = c.pack
                demoTrack = c.track
                demoTitle = c.title
                demoQueue = c.cues
            } else {
                guard !Self.demoScript.isEmpty else { return }
                demoQueue = Self.demoScript.map {
                    SubtitleCue(start: 0, end: 2.6, zh: $0.zh, src: $0.src, speaker: "")
                }
                demoPack = "npc"
                demoTrack = 0
                demoTitle = "内置示例"
            }
            guard !demoQueue.isEmpty else { return }
        }

        let cue = demoQueue.removeFirst()
        let n = (demoCounts[cue.zh] ?? 0) + 1
        demoCounts[cue.zh] = n

        view.packId = demoPack
        view.trackName = demoTitle
        view.subtitle = cue.zh
        view.sourceText = cue.src
        view.repeatCount = n
        view.position += max(0.5, cue.end - cue.start)

        appendLine(pack: demoPack, track: demoTrack, zh: cue.zh, src: cue.src, count: n, conf: 0.86 + Double.random(in: 0...0.12))

        let dur = max(0.9, min(5.0, cue.end - cue.start))
        demoNextAt = now + dur + (demoQueue.isEmpty ? 1.5 : 0)
    }

    // MARK: - 识别参数

    private func applyTuning(to sess: UnsafeMutableRawPointer) {
        let p = RecognitionSettings.profile
        gs_session_configure(sess, RecognitionSettings.silenceDb, p.votes, p.margin, RecognitionSettings.micGain)
        gs_session_configure_advanced(sess, p.tier, 0)
    }

    /// 设置页改动后立即生效（不重启采集）
    /// 警频判定最少票数（设置项，默认 5）
    static var policeMinVotes: Int {
        let v = UserDefaults.standard.object(forKey: "police.minVotes") as? Int ?? 5
        return min(max(v, 3), 14)
    }

    /// 切换警频库后需要重建会话（重新挂载/摘除）
    func applyPoliceLibChange() {
        guard view.running else { return }
        appendAppLog("警频库开关变更 → 重建会话")
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.start()
        }
    }

    func applyPoliceVotesNow() {
        guard let sess = session else { return }
        gs_session_set_police_min_votes(sess, Int32(Self.policeMinVotes))
        view.statusText = "警频最少票数已设为 \(Self.policeMinVotes)"
    }

    func applyTuningNow() {
        guard let sess = session else { return }
        stepQueue.async { [weak self] in self?.sessionLock.lock(); self?.applyTuning(to: sess); self?.sessionLock.unlock() }
        restartTimer()
        view.statusText = "参数已更新：" + RecognitionSettings.summary
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: RecognitionSettings.profile.interval, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func buildSession(sampleRate rate: Double, channels ch: Int) {
        sampleRate = Int32(max(8000, min(96000, rate.rounded())))
        channels = Int32(max(1, min(2, ch)))

        var handles: [UnsafeMutableRawPointer] = []
        var roles: [Int32] = []
        var policePack: EnginePack?
        var policeDurations: [Double] = []
        var policeIndex: Int32 = -1
        var totalTracks = 0
        var firstError = ""

        for (i, pack) in packs.enumerated() {
            let durs = readDurations(pack.subtitles)
            totalTracks += durs.count
            if pack.id == "police" {
                policePack = pack
                policeDurations = durs
                // 用“已打开的索引数量”决定 lib_index，而不是 packs 里的序号：
                // police 不在索引数组里，序号会和别的库撞车
                policeIndex = Int32(handles.count)
                continue
            }
            var err = [CChar](repeating: 0, count: 256)
            let handle = pack.fpIndex.path.withCString { path in
                gs_index_open(path, &err, 256)
            }
            guard let handle else {
                firstError = "索引打开失败：\(pack.id) — \(String(cString: err))"
                break
            }
            if !durs.isEmpty {
                durs.withUnsafeBufferPointer { buf in
                    gs_index_set_durations(handle, buf.baseAddress, Int32(durs.count))
                }
            }
            handles.append(handle)
            roles.append(pack.id == "npc" ? 1 : 0)
        }

        if !firstError.isEmpty {
            for h in handles { gs_index_close(h) }
            DispatchQueue.main.async { self.view.statusText = firstError }
            return
        }

        var rawHandles: [UnsafeMutableRawPointer?] = handles.map { Optional($0) }
        var newSession: UnsafeMutableRawPointer?
        rawHandles.withUnsafeMutableBufferPointer { hbuf in
            roles.withUnsafeBufferPointer { rbuf in
                newSession = gs_session_create(hbuf.baseAddress, rbuf.baseAddress,
                                               Int32(roles.count), sampleRate, channels)
            }
        }
        guard let sess = newSession else {
            for h in handles { gs_index_close(h) }
            DispatchQueue.main.async { self.view.statusText = "识别会话创建失败" }
            return
        }

        indexHandles = handles
        session = sess
        applyTuning(to: sess)
        gs_session_set_police_min_votes(sess, Int32(Self.policeMinVotes))

        var policeNote = "未挂载警频"
        let policeOn = (UserDefaults.standard.object(forKey: "police.lib.enabled") as? Bool) ?? true
        if let pp = policePack, policeOn {
            var err = [CChar](repeating: 0, count: 512)
            let ok = pp.fpIndex.path.withCString { fp in
                pp.dir.path.withCString { dir in
                    policeDurations.withUnsafeBufferPointer { dbuf in
                        gs_session_attach_police(sess, fp, dir, dbuf.baseAddress,
                                                 Int32(policeDurations.count), policeIndex,
                                                 &err, 512)
                    }
                }
            }
            if ok != 0 {
                gs_session_set_police_enabled(sess, 1)
                policeNote = "警频已挂载"
            } else {
                policeNote = "警频挂载失败：\(String(cString: err))"
            }
        }

        startEngineLog()
        let summary = "\(packs.count) 个库 / \(totalTracks) 条音轨 · \(policeNote)"
        DispatchQueue.main.async {
            self.view.statusText = "引擎已启动 · " + summary
            self.view.packName = self.packs.map { $0.id }.joined(separator: " + ")
        }
    }

    func stop() {
        usingMic = false
        if let o = activeObserver {
            NotificationCenter.default.removeObserver(o)
            activeObserver = nil
        }
        UIApplication.shared.isIdleTimerDisabled = false
        timer?.invalidate()
        timer = nil
        engineLogTimer?.invalidate()
        engineLogTimer = nil
        capture.stop()
        if let s = session {
            gs_session_destroy(s)
            session = nil
        }
        for h in indexHandles { gs_index_close(h) }
        indexHandles.removeAll()
        view.running = false
    }

    // MARK: - stream audio source

    /// 用 PS5 串流音频作为识别输入（48 kHz / 立体声），不启用麦克风。
    func startStreamSession() {
        usingMic = false
        UIApplication.shared.isIdleTimerDisabled = true
        if view.running, session != nil { return }
        stop()
        view = EngineViewState()
        view.running = true
        view.statusText = "正在准备串流音频识别…"
        view.packName = ""

        packs = discoverPacks()
        guard !packs.isEmpty else {
            view.statusText = "安装包内没有可用资源库"
            view.running = false
            return
        }
        subtitles.configure(packs: packs)
        buildSession(sampleRate: 48000, channels: 2)

        restartTimer()
    }

    func pushStreamPCM(_ samples: [Float], frames: Int, channels: Int) {
        guard let sess = session, frames > 0, channels > 0 else { return }
        if channels == 1 {
            var stereo = [Float](repeating: 0, count: frames * 2)
            for i in 0..<frames {
                let v = samples[i]
                stereo[i * 2] = v
                stereo[i * 2 + 1] = v
            }
            stereo.withUnsafeBufferPointer { buf in
                gs_session_push_interleaved_float(sess, buf.baseAddress, Int32(frames))
            }
            return
        }
        samples.withUnsafeBufferPointer { buf in
            gs_session_push_interleaved_float(sess, buf.baseAddress, Int32(frames))
        }
    }

    // MARK: - step loop

    private static func hms(_ t: TimeInterval) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    private func writeLog(_ line: String) {
        logQueue.async { [weak self] in
            self?.writeLogSync(line)
        }
    }

    private func writeLogSync(_ line: String) {
        let url = logFileURL
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            try? h.seekToEnd()
            try? h.write(contentsOf: Data(line.utf8))
            try? h.close()
        }
    }

    private func startMainWatchdog() {
        mainWatchdog?.cancel()
        let t = DispatchSource.makeTimerSource(queue: watchQueue)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let now = Date().timeIntervalSince1970
            // step 卡住单独记一条
            if self.stepStartedAt > 0, now - self.stepStartedAt > 5, !self.stepStallLogged {
                self.stepStallLogged = true
                self.writeLog("===\(Self.hms(now)) ===\n[app] step 卡住 \(String(format: "%.1f", now - self.stepStartedAt))s\n")
            }
            if self.mainTickAt > 0, now - self.mainTickAt > 2.0, !self.mainStallPending {
                self.mainStallPending = true
                self.writeLog("=== \(Self.hms(now)) ===\n[app] 主线程无响应 \(String(format: "%.1f", now - self.mainTickAt))s\n")
            }
        }
        t.resume()
        mainWatchdog = t
    }

    private func tick() {
        mainPhase = "tick"
        defer { mainPhase = "idle" }
        // 主线程恢复时记一条
        let nowMain = Date().timeIntervalSince1970
        if mainStallPending, mainTickAt > 0 {
            mainStallPending = false
            writeLog("=== \(Self.hms(nowMain)) ===\n[app] 主线程恢复，停顿 \(String(format: "%.1f", nowMain - mainTickAt))s\n")
        }
        mainTickAt = nowMain

        // 采集看门狗：麦克风被系统打断后会一直吐 -73dBFS，检测到就重建采集
        if view.running, usingMic, let sess = session {
            let wall = Date().timeIntervalSince1970
            let last = capture.lastBufferAt
            // 采集层还在，但已经连续 5 秒没送来任何音频帧 → 判定中断
            if last > 0, wall - last > 4.0 {
                if deadAudioSince == 0 {
                    deadAudioSince = wall
                } else if wall - deadAudioSince > 0.4 {
                    deadAudioSince = 0
                    self.audioStalled = true
                    capture.resetBufferClock()
                    capture.stop()
                    capture.start()

                    // 只在连续两次重启仍无帧时才重置引擎：
                    // 重置会让锁定状态清零，本身就会造成一次"丢失"
                    restartStreak += 1
                    let gap = String(format: "%.1f", wall - last)
                    if restartStreak >= 2 {
                        self.stepQueue.async { self.sessionLock.lock(); gs_session_reset(sess); self.sessionLock.unlock() }
                        restartStreak = 0
                        self.appendAppLog("采集中断 \(gap)s → 重启采集 + 重置引擎（连续第 2 次）")
                    } else {
                        self.appendAppLog("采集中断 \(gap)s → 仅重启采集（保留锁定状态）")
                    }
                    view.statusText = "音频中断，已自动重启采集"
                }
            } else {
                deadAudioSince = 0
            }
        }

        guard !stepInFlight, let sess = session else { return }
        stepInFlight = true
        stepStartedAt = Date().timeIntervalSince1970
        stepStallLogged = false
        let now = Date().timeIntervalSince1970
        stepQueue.async { [weak self] in
            guard let self else { return }
            var out = [Double](repeating: 0, count: 29)
            out.withUnsafeMutableBufferPointer { buf in
                gs_session_step(sess, now, buf.baseAddress)
            }
            let state = Int(out[0])
            let track = Int(out[1])
            let pos = out[2]
            let conf = out[3]
            let votes = Int(out[4])
            let rarity = out[28]
            let level = out[5]
            let libIndex = Int(out[8])

            var label = "监听中"
            switch state {
            case 1: label = "切换中"
            case 2: label = "已锁定"
            case 3: label = "信号丢失"
            default: label = "监听中"
            }

            var title = ""
            var zh = ""
            var src = ""
            var primaryRepeat = 0
            var primaryKey: String?
            var activePackId = ""
            if track > 0 && libIndex >= 0 && libIndex < self.packs.count {
                let packId = self.packs[libIndex].id
                activePackId = packId
                title = self.subtitles.title(packId: packId, track: track)
                let win = self.subtitles.window(packId: packId, track: track, position: pos)
                if let cue = win.current {
                    zh = cue.zh
                    src = cue.src
                    let key = "\(packId)|\(track)|\(Int((cue.start * 10).rounded()))"
                    primaryKey = key
                    if key != self.lastPrimaryKey {
                        self.lastPrimaryKey = key
                        primaryRepeat = HistoryLog.shared.record(pack: packId, track: track, cue: cue, confidence: conf, votes: votes, rarity: rarity)
                        self.lastPrimaryRepeat = primaryRepeat
                    } else {
                        primaryRepeat = self.lastPrimaryRepeat
                    }
                }
            }

            // 后台域（电台/音乐）：与前景同时存在时用于双行字幕
            let bgTrack = Int(out[26])
            let bgLibIndex = Int(out[25])
            let bgPos = out[27]
            var bgPackId = ""
            var bgTitle = ""
            var bgZh = ""
            var bgSrc = ""
            var bgRepeat = 0
            if bgTrack > 0 && bgLibIndex >= 0 && bgLibIndex < self.packs.count {
                let pid = self.packs[bgLibIndex].id
                if !(bgTrack == track && pid == activePackId) {
                    bgPackId = pid
                    bgTitle = self.subtitles.title(packId: pid, track: bgTrack)
                    if let cue = self.subtitles.cue(packId: pid, track: bgTrack, position: bgPos) {
                        bgZh = cue.zh
                        bgSrc = cue.src
                        let key = "\(pid)|\(bgTrack)|\(Int((cue.start * 10).rounded()))"
                        if key != self.lastSecondaryKey {
                            self.lastSecondaryKey = key
                            bgRepeat = HistoryLog.shared.record(pack: pid, track: bgTrack, cue: cue, confidence: conf, votes: votes, rarity: rarity)
                            self.lastSecondaryRepeat = bgRepeat
                        } else {
                            bgRepeat = self.lastSecondaryRepeat
                        }
                    }
                }
            }

            DispatchQueue.main.async {
                // state=3 时区分"安静"与"真断"：低于静音阈值就是环境安静，不是故障
                let gate = RecognitionSettings.silenceDb
                let quiet = level < gate + 8
                if self.audioStalled {
                    self.view.stateLabel = "音频中断"
                    self.showLossBanner = true
                } else if state == 2 {
                    self.view.stateLabel = "识别中"
                    self.showLossBanner = false
                } else if quiet {
                    self.view.stateLabel = "等待对话"
                    self.showLossBanner = false
                } else {
                    self.view.stateLabel = "识别中"
                    self.showLossBanner = false
                }
                self.view.packId = activePackId
                self.view.trackName = title
                self.view.subtitle = zh
                self.view.sourceText = src
                self.view.repeatCount = primaryRepeat
                if let key = primaryKey, key != self.lastLineKey, !zh.isEmpty {
                    self.lastLineKey = key
                    self.appendLine(pack: activePackId, track: track, zh: zh, src: src, count: primaryRepeat, conf: conf, votes: votes, rarity: rarity)
                }
                self.view.secondaryPackId = bgPackId
                self.view.secondaryTrackName = bgTitle
                self.view.secondarySubtitle = bgZh
                self.view.secondarySourceText = bgSrc
                self.view.secondaryRepeat = bgRepeat
                self.view.position = pos
                self.view.confidence = conf
                self.view.levelDb = level
                self.lastLevelDb = level
                self.stepInFlight = false
                let cost = Date().timeIntervalSince1970 - self.stepStartedAt
                if self.stepStartedAt > 0, cost > 1.0 {
                    self.appendAppLog(String(format: "step 耗时 %.1fs（lib=%d trk=%d）", cost, Int(out[8]), Int(out[1])))
                }
                self.stepStartedAt = 0
            }
        }
    }
}
