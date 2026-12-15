import Foundation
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
    var prevSubtitle: String = ""
    var nextSubtitle: String = ""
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
            guard let self else { return }
            self.buildSession(sampleRate: rate, channels: ch)
        }
        capture.onFrames = { [weak self] samples, frames in
            guard let self, let sess = self.session else { return }
            samples.withUnsafeBufferPointer { buf in
                gs_session_push_interleaved_float(sess, buf.baseAddress, Int32(frames))
            }
        }
        capture.onError = { [weak self] message in
            DispatchQueue.main.async {
                self?.view.statusText = message
            }
        }
        capture.start()

        restartTimer()
    }

    private func appendLine(pack: String, track: Int, zh: String, src: String, count: Int) {
        lines.append(SubtitleLine(pack: pack, track: track, zh: zh, src: src, at: Date(), count: count))
        if lines.count > 200 { lines.removeFirst(lines.count - 200) }
    }

    // MARK: - 识别参数

    private func applyTuning(to sess: UnsafeMutableRawPointer) {
        let p = RecognitionSettings.profile
        gs_session_configure(sess, RecognitionSettings.silenceDb, p.votes, p.margin, RecognitionSettings.micGain)
        gs_session_configure_advanced(sess, p.tier, 0)
    }

    /// 设置页改动后立即生效（不重启采集）
    func applyTuningNow() {
        guard let sess = session else { return }
        applyTuning(to: sess)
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
                policeIndex = Int32(i)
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

        var policeNote = "未挂载警频"
        if let pp = policePack {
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

        let summary = "\(packs.count) 个库 / \(totalTracks) 条音轨 · \(policeNote)"
        DispatchQueue.main.async {
            self.view.statusText = "引擎已启动 · " + summary
            self.view.packName = self.packs.map { $0.id }.joined(separator: " + ")
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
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

    private func tick() {
        guard !stepInFlight, let sess = session else { return }
        stepInFlight = true
        let now = Date().timeIntervalSince1970
        stepQueue.async { [weak self] in
            guard let self else { return }
            var out = [Double](repeating: 0, count: 28)
            out.withUnsafeMutableBufferPointer { buf in
                gs_session_step(sess, now, buf.baseAddress)
            }
            let state = Int(out[0])
            let track = Int(out[1])
            let pos = out[2]
            let conf = out[3]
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
            var prevZh = ""
            var nextZh = ""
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
                    prevZh = win.prev?.zh ?? ""
                    nextZh = win.next?.zh ?? ""
                    let key = "\(packId)|\(track)|\(Int((cue.start * 10).rounded()))"
                    primaryKey = key
                    if key != self.lastPrimaryKey {
                        self.lastPrimaryKey = key
                        primaryRepeat = HistoryLog.shared.record(pack: packId, track: track, cue: cue)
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
                            bgRepeat = HistoryLog.shared.record(pack: pid, track: bgTrack, cue: cue)
                            self.lastSecondaryRepeat = bgRepeat
                        } else {
                            bgRepeat = self.lastSecondaryRepeat
                        }
                    }
                }
            }

            DispatchQueue.main.async {
                self.view.stateLabel = label
                self.view.packId = activePackId
                self.view.trackName = title
                self.view.subtitle = zh
                self.view.prevSubtitle = prevZh
                self.view.nextSubtitle = nextZh
                self.view.sourceText = src
                self.view.repeatCount = primaryRepeat
                if let key = primaryKey, key != self.lastLineKey, !zh.isEmpty {
                    self.lastLineKey = key
                    self.appendLine(pack: activePackId, track: track, zh: zh, src: src, count: primaryRepeat)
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
            }
        }
    }
}
