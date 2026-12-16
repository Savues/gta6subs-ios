import AVFoundation

final class AudioCapture {
    private let engine = AVAudioEngine()
    private var running = false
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
        onError?("音频已恢复（\(reason)）")
        // 服务重置后类别会丢，重新设一次
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement,
                                 options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        running = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.startEngine()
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

    private func startEngine() {
        guard !running else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord,
                                    mode: .measurement,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                onError?("麦克风不可用（格式无效）")
                return
            }
            let channels = Int(format.channelCount)
            if onReady != nil {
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
        } catch {
            onError?("音频启动失败：\(error.localizedDescription)")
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
        try? AVAudioSession.sharedInstance().setActive(false,
                                                       options: [.notifyOthersOnDeactivation])
    }
}
