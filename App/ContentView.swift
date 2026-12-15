import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: PackStore
    @StateObject private var engine = EngineCore()
    @StateObject private var stream = StreamController()

    @AppStorage("subtitleScale") private var subtitleScale: Double = 1.0
    @AppStorage("enScale") private var enScale: Double = 0.52
    @AppStorage("dimOpacity") private var dimOpacity: Double = 0.38
    @AppStorage("returnDelay") private var returnDelay: Double = 3.0

    @State private var host: String = ""
    @State private var psnId: String = ""
    @State private var pin: String = ""
    @State private var showFullScreen = false
    @State private var presetIndex: Int = RecognitionSettings.presetIndex
    @State private var micGain: Double = RecognitionSettings.micGain
    @State private var silenceDb: Double = RecognitionSettings.silenceDb

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    subtitleCard
                    tuningCard
                    displaySettingsCard
                    streamCard
                    packCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(backgroundGradient)
            .navigationTitle("GTA6 中文字幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        store.reload()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .onAppear {
            store.reload()
            stream.engine = engine
        }
        .fullScreenCover(isPresented: $showFullScreen) {
            FullScreenSubtitles(state: engine.view, lines: engine.lines)
        }
    }

    // MARK: - 背景

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.06, green: 0.07, blue: 0.12),
                Color(red: 0.10, green: 0.08, blue: 0.16),
                Color(red: 0.05, green: 0.05, blue: 0.09)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    // MARK: - 识别参数

    private var tuningCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("识别参数")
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

            HStack(spacing: 10) {
                Text("麦克风增益")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.6))
                Slider(value: $micGain, in: 0.5...6.0, step: 0.1)
                    .onChange(of: micGain) { value in
                        RecognitionSettings.micGain = value
                        engine.applyTuningNow()
                    }
                Text(String(format: "%.1f", micGain))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(width: 34, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Text("静音阈值")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.6))
                Slider(value: $silenceDb, in: -90 ... -40, step: 1)
                    .onChange(of: silenceDb) { value in
                        RecognitionSettings.silenceDb = value
                        engine.applyTuningNow()
                    }
                Text("\(Int(silenceDb))dB")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(width: 34, alignment: .trailing)
            }

            Text("增益对麦克风和串流都生效。电视音量小就往上加；串流有削波（置信度反而降）就降到 1.8 左右。静音阈值越接近 0 越容易丢音，-78 基本不设门槛。")
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.3))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .glassCard()
    }

    // MARK: - 字幕预览

    private var subtitleCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(engine.view.stateLabel == "已锁定" ? accentColor : Color.white.opacity(0.3))
                    .frame(width: 8, height: 8)
                Text(engine.view.stateLabel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                if !engine.view.packId.isEmpty {
                    Text(engine.view.packId.uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.22), in: Capsule())
                        .foregroundColor(accentColor)
                }
                if engine.view.repeatCount >= 2 {
                    Text("重播 ×\(engine.view.repeatCount)")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.22), in: Capsule())
                        .foregroundColor(.orange)
                }
                Spacer()
                Text(String(format: "%.0f dB", engine.view.levelDb))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.35))
            }

            Text(engine.view.trackName.isEmpty ? "—" : engine.view.trackName)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.5))
                .lineLimit(1)

            if engine.lines.isEmpty {
                Text("（等待识别…）")
                    .font(.system(size: previewFontSize, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LiveSubtitleView(lines: engine.lines, baseSize: previewFontSize, visibleRows: 3)
            }

            if !engine.view.sourceText.isEmpty {
                Text(engine.view.sourceText)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.38))
                    .lineLimit(2)
            }

            if engine.view.hasSecondary {
                Divider().overlay(Color.white.opacity(0.12))
                HStack(alignment: .top, spacing: 8) {
                    Text(engine.view.secondaryPackId.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .foregroundColor(.white.opacity(0.55))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(engine.view.secondaryTrackName)
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.35))
                            .lineLimit(1)
                        Text(engine.view.secondarySubtitle)
                            .font(.system(size: previewFontSize * 0.58, weight: .semibold))
                            .foregroundColor(.white.opacity(0.62))
                            .lineLimit(2)
                            .minimumScaleFactor(0.5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                showFullScreen = true
            } label: {
                Label("全屏字幕", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(accentColor.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundColor(accentColor)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .glassCard()
        .onTapGesture { showFullScreen = true }
    }

    private var previewFontSize: CGFloat {
        let base: CGFloat = engine.view.packId == "police" ? 32 : 24
        return base * min(max(subtitleScale, 0.6), 2.0)
    }

    private var accentColor: Color {
        if engine.view.packId == "police" { return Color(red: 0.42, green: 0.68, blue: 1.0) }
        if engine.view.packId == "npc" { return Color(red: 0.75, green: 0.85, blue: 0.55) }
        return Color(red: 0.98, green: 0.55, blue: 0.85)
    }

    // MARK: - 字幕设置

    private var displaySettingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("字幕显示")

            Toggle(isOn: Binding(get: { engine.demoMode },
                                 set: { on in
                                     if on { engine.startDemo() } else { engine.stopDemo() }
                                 })) {
                Label("演示模式（不采集音频，循环示例字幕）", systemImage: "play.rectangle.on.rectangle")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.8))
            }
            .tint(accentColor)

            HStack(spacing: 12) {
                Image(systemName: "textformat.size.smaller")
                    .foregroundColor(.white.opacity(0.4))
                Slider(value: $subtitleScale, in: 0.6...2.0, step: 0.05)
                    .tint(accentColor)
                Image(systemName: "textformat.size.larger")
                    .foregroundColor(.white.opacity(0.4))
                Text(String(format: "%.0f%%", subtitleScale * 100))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(width: 46, alignment: .trailing)
            }

            Divider().overlay(Color.white.opacity(0.10))

            HStack(spacing: 10) {
                Text("英文比例").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                Slider(value: $enScale, in: 0.3...1.0, step: 0.02)
                Text(String(format: "%.0f%%", enScale * 100))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5)).frame(width: 40, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Text("上下句淡化").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                Slider(value: $dimOpacity, in: 0.15...0.8, step: 0.02)
                Text(String(format: "%.0f%%", dimOpacity * 100))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5)).frame(width: 40, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Text("回跳延迟").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                Slider(value: $returnDelay, in: 1...8, step: 0.5)
                Text(String(format: "%.1fs", returnDelay))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5)).frame(width: 40, alignment: .trailing)
            }

            Text("上滑可回看历史字幕；停手后按「回跳延迟」自动回到最新。识别与落盘不受浏览影响。")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.32))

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
        }
        .padding(18)
        .glassCard()
    }

    // MARK: - 串流

    private var streamCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("PS5 串流（只用音频）")
                Spacer()
                Text(stream.streaming ? "串流中" : (stream.registered ? "已注册" : "未连接"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(stream.streaming ? Color(red: 0.45, green: 0.9, blue: 0.6) : .white.opacity(0.35))
            }

            glassField(text: $host) {
                TextField("", text: $host, prompt: Text("PS5 的 IPv4，例如 192.168.1.109").foregroundColor(.white.opacity(0.3)))
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            glassField(text: $psnId) {
                TextField("", text: $psnId, prompt: Text("PSN Account-ID（必填，Base64 或十进制）").foregroundColor(.white.opacity(0.3)))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            glassField(text: $pin) {
                TextField("", text: $pin, prompt: Text("配对码 PIN（8 位数字）").foregroundColor(.white.opacity(0.3)))
                    .keyboardType(.numberPad)
            }

            Text(stream.status)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.5))

            HStack(spacing: 10) {
                Button("注册") {
                    stream.register(host: host, psnId: psnId, pin: pin)
                }
                .buttonStyle(GlassButtonStyle(tint: .white.opacity(0.12)))

                Button("连接并出字幕") {
                    stream.connect(host: host, psnId: psnId)
                }
                .buttonStyle(GlassButtonStyle(tint: accentColor.opacity(0.35)))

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
                    ForEach(stream.logLines.suffix(8), id: \.self) { line in
                        Text(line)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.white.opacity(0.28))
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(18)
        .glassCard()
    }

    // MARK: - 资源库

    private var packCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("资源库")
            Text(store.summary)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.35))
                .lineLimit(2)
            if store.packs.isEmpty {
                Text(store.lastError.isEmpty ? "没有找到资源库" : store.lastError)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.4))
            } else {
                ForEach(store.packs) { pack in
                    HStack(spacing: 6) {
                        Text(pack.id)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                        Text(pack.source == "Documents" ? "容器内" : "包内")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.12), in: Capsule())
                            .foregroundColor(.white.opacity(0.5))
                        Spacer()
                        Text("\(pack.files.count) 文件 · \(pack.sizeText)")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.35))
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(18)
        .glassCard()
    }

    // MARK: - 组件

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white.opacity(0.45))
    }

    private func glassField<Content: View>(text: Binding<String>, @ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.system(size: 15))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.white.opacity(0.12), lineWidth: 1)
            )
    }
}

// MARK: - 液态玻璃样式

struct GlassCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.25), .white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }
}

extension View {
    func glassCard() -> some View { modifier(GlassCardModifier()) }
}

struct GlassButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white.opacity(0.92))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.white.opacity(0.15), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView().environmentObject(PackStore())
    }
}
