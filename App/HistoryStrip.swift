import SwiftUI

/// 屏幕底部常驻的历史条：宽屏自动分栏，点击手柄或按钮收起。
struct HistoryStrip: View {
    let lines: [SubtitleLine]
    @Binding var expanded: Bool
    @ObservedObject var engine: EngineCore
    /// 字幕区当前可见的行 id（由 SubtitleStage 实测得出），这里要排除
    var exclude: Set<UUID> = []
    var onSelect: ((SubtitleLine) -> Void)? = nil
    /// 点历史条标题 → 唤出顶栏菜单
    var onWake: (() -> Void)? = nil
    @ObservedObject private var clock = SirenClock.shared

    private var statusTint: Color {
        if engine.audioStalled { return Color(red: 1.0, green: 0.36, blue: 0.32) }
        switch engine.view.stateLabel {
        case "识别中": return Color(red: 0.38, green: 0.85, blue: 0.55)
        default:       return Color(red: 0.62, green: 0.66, blue: 0.75)
        }
    }

    /// 去掉屏幕上正在显示的那些，再取最近 60 条；全量在「全部历史」里
    private var ordered: [SubtitleLine] {
        Array(lines.reversed().filter { !exclude.contains($0.id) }.prefix(60))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // 中间：识别状态（真正居中在这整行）
                HStack(spacing: 6) {
                    if engine.view.running {
                        Circle()
                            .fill(statusTint)
                            .frame(width: 6, height: 6)
                        Text(engine.view.stateLabel)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(statusTint)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background(statusTint.opacity(0.16), in: Capsule())
                .overlay(Capsule().stroke(statusTint.opacity(0.35), lineWidth: 1))
                .opacity(engine.view.running ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: engine.view.stateLabel)
                .contentShape(Rectangle())
                .onTapGesture { onWake?() }

                HStack(spacing: 0) {
                    Button {
                        onWake?()
                    } label: {
                        HStack(spacing: 6) {
                            Text("历史")
                                .font(.system(size: 10, weight: .semibold))
                                .kerning(0.8)
                                .foregroundColor(.white.opacity(0.34))
                            Text("\(lines.count)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.white.opacity(0.22))
                        }
                        .padding(.leading, 18)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)

                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) { expanded.toggle() }
                    } label: {
                        Image(systemName: expanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white.opacity(0.35))
                            .frame(width: 44, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 8)
                }
            }
            .frame(height: 26)
            .contentShape(Rectangle())

            if expanded {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)],
                              alignment: .leading, spacing: 0) {
                        ForEach(ordered) { line in
                            Button {
                                onSelect?(line)
                            } label: {
                                entry(line)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
                .transition(.opacity)
            }
        }
        .background(StripBackground())
        .overlay(alignment: .top) { LevelDivider(engine: engine) }
    }

    private func color(_ pack: String) -> Color {
        switch pack {
        case "police": return clock.policeColor
        case "npc": return Color(red: 0.75, green: 0.85, blue: 0.55)
        case "radio": return Color(red: 0.96, green: 0.55, blue: 0.85)
        case "music": return Color(red: 0.71, green: 0.61, blue: 1.0)
        default: return .gray
        }
    }

    private func tag(_ pack: String) -> String {
        switch pack {
        case "police": return "POLICE RADIO"
        case "npc": return "NPC CHAT"
        case "radio": return "RADIO NEWS"
        case "music": return "MUSIC"
        default: return pack.uppercased()
        }
    }

    private func entry(_ line: SubtitleLine) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(Self.timeFmt.string(from: line.at))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(.white.opacity(0.26))
                Text(tag(line.pack))
                    .font(.system(size: 8, weight: .heavy))
                    .kerning(0.8)
                    .foregroundColor(color(line.pack).opacity(0.8))
                if line.count >= 2 {
                    Text("×\(line.count)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.orange.opacity(0.85))
                }
                Spacer(minLength: 0)
            }
            if !line.zh.isEmpty {
                Text(line.zh)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.62))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !line.zh.isEmpty, !line.src.isEmpty {
                Text(line.src)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.26))
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.045)).frame(height: 0.5)
        }
    }

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}


/// 字幕区与历史区之间的分隔线：本身就是电平指示。
/// 底槽常驻（1pt，白 7%），填充段随音量伸缩。
struct LevelDivider: View {
    @ObservedObject var engine: EngineCore
    @ObservedObject private var siren = SirenClock.shared

    @State private var level: CGFloat = 0
    private let ticker = Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()

    /// 跟着当前字幕的来源走；警频用与竖条同相位的红蓝
    private var accent: Color {
        switch engine.view.packId {
        case "police": return siren.policeColor.opacity(0.75)
        case "npc":    return Color(red: 0.75, green: 0.85, blue: 0.55).opacity(0.65)
        case "radio":  return Color(red: 0.96, green: 0.55, blue: 0.85).opacity(0.65)
        case "music":  return Color(red: 0.71, green: 0.61, blue: 1.0).opacity(0.65)
        default:       return Color.white.opacity(0.32)
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 1)
                Rectangle()
                    .fill(accent)
                    .frame(width: max(0, geo.size.width * level), height: 1)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.3), value: engine.view.packId)
        .animation(.easeInOut(duration: 0.3), value: siren.red)
        .onReceive(ticker) { _ in
            let raw: Double
            if engine.demoMode {
                let t = Date().timeIntervalSinceReferenceDate
                let phrase = sin(t * 0.62) * 0.5 + 0.5
                let syllable = sin(t * 7.3) * 0.12
                raw = max(0.03, min(1, 0.12 + phrase * 0.72 + syllable + Double.random(in: -0.05...0.05)))
            } else {
                raw = max(0, min(1, (engine.view.levelDb + 58) / 42))
            }
            level += (CGFloat(raw) - level) * 0.35
        }
    }
}
