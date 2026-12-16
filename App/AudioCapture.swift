import AVFoundation

final class AudioCapture {
    private let engine = AVAudioEngine()
    private var running = false
    private var restarting = false
    private var lastRestartAt: TimeInterval = 0
    private let restartCooldown: TimeInterval = 3.0
    private var startRetries = 0
    private var lastReadySignature = ""
    /// 最后一次收到音频帧的墙钟时间；0 表示还没开始
    private(set) var lastBufferAt: TimeInterval = 0

    private var observers: [NSObjectProtocol] = []

    var onFrames: (([Float], Int) -> Void)?
    var onReady: ((Double, Int) -> Void)?
    var onError: ((String) -> Void)?

    init() {
        let center = NotificationCenter.default
        let nc = NotificationCenter.default as NotificationCenter
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            self.restart(reason: "中断结束")
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification,
                                        object: nil, queue: .main) { [weak self] _ in
            self?.restart(reason: "音频路由变化")
        })
        // 引擎自身配置变化会静默停止，必须重启（常见于拔插耳机、切换输出）
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange,
                                        object: engine, queue: .main) { [weak self] _ in
            self?.restart(reason: "引擎配置变化")
        })
        // 音频服务重启：所有引擎失效，且不会触发 interruption
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                        object: nil, queue: .main) { [weak self] _ in
            self?.restart(reason: "音频服务重置")
        })
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// 采集失效时重建引擎（AVAudioSession 被打断后用）
    func restart(reason: String) {
        guard running else { return }
        // 我们自己的 stop/start 也会触发「引擎配置变化」，不设冷却会自我循环
        let now = Date().timeIntervalSince1970
        guard !restarting, now - lastRestartAt > restartCooldown else { return }
        restarting = true
        lastRestartAt = now
        onError?("音频已恢复（\(reason)）")
        // 服务重置后类别会丢，重新设一次
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement,
                                 options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        running = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.startEngine()
            self.restarting = false
        }
    }

    func start() {
        guard !running else { return }
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { [weak self] granted in
            guard let self else { return }
            if !granted {
                self.onError?("麦克风权限被拒绝，请到 设置 → 隐私与安全性 → 麦克风 里打开")
                return
            }
            DispatchQueue.main.async { self.startEngine() }
        }
    }

    /// 激活会话。若系统拒绝打断型配置（'!act' = 560557684，
    /// 常见于后台/被宿主占用），降级为混音模式再试。
    private func activate(_ session: AVAudioSession) throws {
        do {
            try session.setActive(true)
            return
        } catch let e as NSError where e.code == 560_557_684 {
            onError?("会话拒绝独占（'!act'），降级为混音模式")
            try? session.setCategory(.playAndRecord, mode: .measurement,
                                     options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            // 其他错误：短暂等待后重试一次
            Thread.sleep(forTimeInterval: 0.15)
            try session.setActive(true)
        }
    }

    private func startEngine() {
        guard !running else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord,
                                    mode: .measurement,
                                    options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
            try activate(session)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                onError?("麦克风不可用（格式无效）")
                return
            }
            let channels = Int(format.channelCount)
            let sig = "\(format.sampleRate)/\(channels)"
            if sig != lastReadySignature {
                lastReadySignature = sig
                onReady?(format.sampleRate, channels)
            }

            input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
                guard let self, let data = buffer.floatChannelData else { return }
                let frames = Int(buffer.frameLength)
                if frames <= 0 { return }
                self.lastBufferAt = Date().timeIntervalSince1970
                var interleaved = [Float](repeating: 0, count: frames * channels)
                for c in 0..<channels {
                    let src = data[c]
                    for i in 0..<frames {
                        interleaved[i * channels + c] = src[i]
                    }
                }
                self.onFrames?(interleaved, frames)
            }

            engine.prepare()
            try engine.start()
            running = true
            startRetries = 0
            restarting = false
            lastRestartAt = Date().timeIntervalSince1970
            onError?("采集已启动 \(Int(format.sampleRate))Hz/\(channels)ch")
        } catch {
            running = false
            onError?("音频启动失败：\(error.localizedDescription)（code=\((error as NSError).code)）")
            startRetries += 1
            if startRetries <= 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(startRetries) * 0.8) { [weak self] in
                    guard let self, self.running == false else { return }
                    self.startEngine()
                }
            }
        }
    }

    /// 重启前重置计时，避免看门狗连环触发
    func resetBufferClock() {
        lastBufferAt = Date().timeIntervalSince1970
    }

    func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        // 不要 setActive(false)：反复关闭/激活会拿到 '!act'，会话保持激活即可
    }
}
