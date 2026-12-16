import SwiftUI
import UIKit

/// 所有设置集中在这里，主界面只留字幕和历史。
struct SettingsSheet: View {
    @ObservedObject var engine: EngineCore
    @ObservedObject var stream: StreamController
    @EnvironmentObject var store: PackStore
    @Environment(\.dismiss) private var dismiss

    @AppStorage("font.cur.zh") private var curZh: Double = 1.0
    @AppStorage("font.cur.en") private var curEn: Double = 0.52
    @AppStorage("dimOpacity") private var dimOpacity: Double = 0.40
    @AppStorage("font.old.zh") private var oldZh: Double = 0.72
    @AppStorage("font.old.en") private var oldEn: Double = 0.40
    @AppStorage("police.minVotes") private var policeVotes: Int = 5
    @AppStorage("min.confidence") private var minConfidence: Double = 0
    @AppStorage("police.lib.enabled") private var policeLibEnabled = true
    @AppStorage("returnDelay") private var returnDelay: Double = 3.0

    @AppStorage("bg.mode") private var bgMode: Int = 2
    @AppStorage("auto.mic") private var autoMic = true
    @AppStorage("restore.limit") private var restoreLimit = 50
    @State private var host = ""
    @State private var psnId = ""
    @State private var pin = ""
    @State private var presetIndex: Int = RecognitionSettings.presetIndex
    @State private var micGain: Double = RecognitionSettings.micGain
    @State private var silenceDb: Double = RecognitionSettings.silenceDb

    private let accent = Color(red: 0.42, green: 0.68, blue: 1.0)

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    controlCard
                    appearanceCard
                    fontCard
                    tuningCard
                    streamCard
                    packCard
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            micGain = RecognitionSettings.micGain
            silenceDb = RecognitionSettings.silenceDb
            presetIndex = RecognitionSettings.presetIndex
        }
    }

    // MARK: - 控制

    private var controlCard: some View {
        card("运行") {
            Text(engine.view.statusText)
                .font(.system(size: 12))
                .foregroundColor(engine.view.running ? Color(red: 0.45, green: 0.9, blue: 0.6) : .white.opacity(0.35))

            HStack(spacing: 10) {
                Button("麦克风识别") { engine.start() }
                    .buttonStyle(GlassButtonStyle(tint: .white.opacity(0.12)))
                Button("停止全部") {
                    engine.stop()
                    stream.stop()
                }
                .buttonStyle(GlassButtonStyle(tint: .white.opacity(0.12)))
            }

            HStack {
                Text("启动恢复历史条数").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                Spacer()
                Text("\(restoreLimit)").font(.system(size: 11, design: .monospaced)).foregroundColor(.white.opacity(0.5))
            }
            Slider(value: Binding(get: { Double(restoreLimit) },
                                  set: { restoreLimit = Int($0) }), in: 0...200, step: 10)
                .tint(accent)

            Toggle(isOn: $autoMic) {
                Text("启动时自动开启麦克风监听")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.8))
            }
            .tint(accent)

            Toggle(isOn: Binding(get: { engine.demoMode },
                                 set: { on in
                                     if on { engine.startDemo() } else { engine.stopDemo() }
                                 })) {
                Text("演示模式（不采集音频）")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.8))
            }
            .tint(accent)
        }
    }

    // MARK: - 外观

    private var appearanceCard: some View {
        card("外观") {
            Picker("", selection: $bgMode) {
                Text("纯黑").tag(0)
                Text("暗灰").tag(1)
                Text("渐变").tag(2)
            }
            .pickerStyle(.segmented)
            Text("纯黑在 OLED 屏幕上像素完全熄灭，最省电；LCD 上看不出差别但也不刺眼。")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.3))
        }
    }

    // MARK: - 字号

    private var fontCard: some View {
        card("字号") {
            slider("当前 · 中文", value: $curZh, range: 0.6...1.8, step: 0.02)
            slider("当前 · 英文", value: $curEn, range: 0.2...1.0, step: 0.02)
            Divider().overlay(Color.white.opacity(0.08))
            slider("历史 · 中文", value: $oldZh, range: 0.30...1.20, step: 0.02)
            slider("历史 · 英文", value: $oldEn, range: 0.15...0.90, step: 0.02)
            slider("历史行亮度", value: $dimOpacity, range: 0.15...0.8, step: 0.02)
            Divider().overlay(Color.white.opacity(0.08))
            slider("回跳延迟", value: $returnDelay, range: 1...8, step: 0.5, suffix: "s")
            Text("四个系数都相对基准字号（按屏幕高度算）。上滑回看，停手后按延迟回到最新。")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.3))
        }
    }

    // MARK: - 识别参数

    private var tuningCard: some View {
        card("识别参数") {
            Text(RecognitionSettings.summary)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.white.opacity(0.38))

            Picker("", selection: $presetIndex) {
                ForEach(RecognitionSettings.presets) { p in
                    Text(p.name).tag(p.id)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: presetIndex) { value in
                RecognitionSettings.presetIndex = value
                engine.applyTuningNow()
            }

            slider("麦克风增益", value: $micGain, range: 0.5...6.0, step: 0.1) {
                RecognitionSettings.micGain = micGain
                engine.applyTuningNow()
            }
            slider("静音阈值", value: $silenceDb, range: -90 ... -40, step: 1, suffix: "dB") {
                RecognitionSettings.silenceDb = silenceDb
                engine.applyTuningNow()
            }

            Toggle(isOn: Binding(get: { policeLibEnabled },
                                 set: { policeLibEnabled = $0; engine.applyPoliceLibChange() })) {
                Text("启用警频库（关闭后不加载 1.1M 轨，用于排查卡顿）")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.7))
            }
            .tint(accent)

            HStack(spacing: 10) {
                Button {
                    engine.startCalibration()
                } label: {
                    Label(engine.calibrating ? "校准中…" : "自动校准（8 秒）",
                          systemImage: "waveform.badge.magnifyingglass")
                }
                .buttonStyle(GlassButtonStyle(tint: accent.opacity(0.28)))
                .disabled(engine.calibrating)

                if !engine.calibrateNote.isEmpty {
                    Text(engine.calibrateNote)
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.35))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: 2) {
                HStack {
                    Text("最低置信度").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                    Spacer()
                    Text(minConfidence <= 0 ? "不过滤" : String(format: "%.0f%%", minConfidence))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.5))
                }
                Slider(value: $minConfidence, in: 0...80, step: 5)
                    .tint(accent)
                Text("低于该值的字幕不显示、不记录。0 表示全部保留。")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.28))
            }

            VStack(spacing: 2) {
                HStack {
                    Text("警频最少票数").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                    Spacer()
                    Text("\(policeVotes)").font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.5))
                }
                Slider(value: Binding(get: { Double(policeVotes) },
                                      set: { policeVotes = Int($0) }), in: 3...14, step: 1)
                    .tint(accent)
                    .onChange(of: policeVotes) { _ in engine.applyPoliceVotesNow() }
                Text("调高可减少警频误报（电台人声被认成调度），代价是真实警情也可能漏掉。")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.28))
            }
        }
    }

    // MARK: - 串流

    private var streamCard: some View {
        card("PS5 串流（只用音频）") {
            HStack {
                Text(stream.streaming ? "串流中" : (stream.registered ? "已注册" : "未连接"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(stream.streaming ? Color(red: 0.45, green: 0.9, blue: 0.6) : .white.opacity(0.35))
                Spacer()
            }

            field("PS5 的 IPv4", text: $host, keyboard: .numbersAndPunctuation)
            field("PSN Account-ID（Base64 或十进制）", text: $psnId)
            field("配对码 PIN（8 位）", text: $pin, keyboard: .numberPad)

            Text(stream.status)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.5))

            HStack(spacing: 10) {
                Button("注册") { stream.register(host: host, psnId: psnId, pin: pin) }
                    .buttonStyle(GlassButtonStyle(tint: .white.opacity(0.12)))
                Button("连接并出字幕") { stream.connect(host: host, psnId: psnId) }
                    .buttonStyle(GlassButtonStyle(tint: accent.opacity(0.35)))
                Button("断开") { stream.stop() }
                    .buttonStyle(GlassButtonStyle(tint: .white.opacity(0.12)))
            }

            if !stream.registKeyHex.isEmpty {
                Text("regist key: \(stream.registKeyHex)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.3))
                    .textSelection(.enabled)
            }

            if !stream.logLines.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(stream.logLines.suffix(6).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.3))
                    }
                }
            }
        }
    }

    // MARK: - 资源

    private var packCard: some View {
        card("资源库") {
            Text(store.summary)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.35))
            if store.packs.isEmpty {
                Text(store.lastError.isEmpty ? "没有找到资源库" : store.lastError)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.4))
            } else {
                ForEach(store.packs) { pack in
                    HStack(spacing: 6) {
                        Text(pack.id).font(.system(size: 13, weight: .medium))
                        Text(pack.source == "Documents" ? "容器内" : "包内")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.white.opacity(0.12), in: Capsule())
                            .foregroundColor(.white.opacity(0.5))
                        Spacer()
                        Text("\(pack.files.count) 文件 · \(pack.sizeText)")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.35))
                    }
                }
            }
            Button("重新扫描") { store.reload() }
                .buttonStyle(GlassButtonStyle(tint: .white.opacity(0.12)))
        }
    }

    // MARK: - 组件

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .kerning(0.4)
                .foregroundColor(.white.opacity(0.45))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private func slider(_ label: String, value: Binding<Double>,
                        range: ClosedRange<Double>, step: Double,
                        suffix: String = "%",
                        onChange: (() -> Void)? = nil) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(label).font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                Spacer()
                Text(suffix == "%" ? String(format: "%.0f%%", value.wrappedValue * 100)
                                   : String(format: "%.1f%@", value.wrappedValue, suffix))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
            }
            Slider(value: value, in: range, step: step)
                .tint(accent)
                .onChange(of: value.wrappedValue) { _ in onChange?() }
        }
    }

    @ViewBuilder
    private func field(_ placeholder: String, text: Binding<String>,
                       keyboard: UIKeyboardType = .default) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundColor(.white.opacity(0.3)))
            .font(.system(size: 13))
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
    }
}
