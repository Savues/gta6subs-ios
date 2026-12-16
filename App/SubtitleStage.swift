import SwiftUI

/// 沉浸式字幕区：新字幕在最上面，旧的自然下移。
/// 字号四档独立可调（当前中/英、历史中/英），警频竖条全部同相位红蓝交替。
struct SubtitleStage: View {
    let lines: [SubtitleLine]
    var baseSize: CGFloat
    var isFullScreen: Bool = false
    /// 点开某一行，查看它的完整对话
    var onSelectLine: ((SubtitleLine) -> Void)? = nil
    /// 报告"当前真正可见"的行 id（按帧相交计算）
    var onVisibleChange: ((Set<UUID>) -> Void)? = nil

    @AppStorage("font.cur.zh") private var curZh: Double = 1.0
    @AppStorage("font.cur.en") private var curEn: Double = 0.52
    @AppStorage("font.old.zh") private var oldZh: Double = 0.72
    @AppStorage("font.old.en") private var oldEn: Double = 0.40
    @AppStorage("returnDelay") private var returnDelay: Double = 3.0
    @AppStorage("dimOpacity") private var dimOpacity: Double = 0.40

    @State private var browsingUntil: Date = .distantPast
    @ObservedObject private var clock = SirenClock.shared
    @State private var lastAutoID: UUID?
    @State private var lastSnapAt: TimeInterval = 0
    /// 布局兜底：同一个顶行只修一次，避免自激
    @State private var layoutSnapID: UUID?
    /// 当前应位于顶部的元素（iOS 17 的 scrollPosition 绑定）
    @State private var topVisibleID: UUID?

    private let ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var isBrowsing: Bool { browsingUntil > Date() }
    /// 只渲染最近 60 条（数据层保留 200），保证布局同步完成
    private var ordered: [SubtitleLine] { Array(lines.reversed().prefix(60)) }

    var body: some View {
        GeometryReader { geo in
        ScrollViewReader { proxy in
            anchoredScroll
                .coordinateSpace(name: "stageSpace")
                .onPreferenceChange(RowFrameKey.self) { frames in
                    handleFrames(frames, proxy: proxy, height: geo.size.height)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { _ in browsingUntil = Date().addingTimeInterval(returnDelay) }
                )
                .onChange(of: lines.last?.id) { id in
                    guard !isBrowsing, id != lastAutoID else { return }
                    lastAutoID = id
                    snapToTopInstantly(proxy)
                }
                .onReceive(ticker) { _ in
                    guard !isBrowsing, lastAutoID != lines.last?.id, let top = ordered.first else { return }
                    lastAutoID = lines.last?.id
                    withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(top.id, anchor: .top) }
                }
                .onAppear {
                    lastAutoID = lines.last?.id
                    snapToTop(proxy, animated: false)
                }
                .onChange(of: geo.size) { _ in
                    lastAutoID = lines.last?.id
                    snapToTopInstantly(proxy)
                }
            }
        }
        }

    // MARK: - 视图片段

    /// iOS 17+：内容增长时保持顶部锚定，不需要每次手动 scrollTo
    @ViewBuilder
    private var anchoredScroll: some View {
        if #available(iOS 17.0, *) {
            scrollContent.defaultScrollAnchor(.top)
        } else {
            scrollContent
        }
    }

    private var scrollContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: isFullScreen ? 10 : 7) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { idx, line in
                        if line.restored, idx > 0, !ordered[idx - 1].restored {
                            divider
                        }
                        row(line, isCurrent: idx == 0 && !line.restored)
                            .id(line.id)
                            .background(
                                GeometryReader { g in
                                    Color.clear.preference(
                                        key: RowFrameKey.self,
                                        value: [line.id: g.frame(in: .named("stageSpace"))]
                                    )
                                }
                            )
                    }
                }
                .padding(.vertical, 4)
                .scrollTargetLayoutIfAvailable()
        }
        .scrollPositionIfAvailable(id: $topVisibleID)
    }

    private func handleFrames(_ frames: [UUID: CGRect], proxy: ScrollViewProxy, height: CGFloat) {
        var vis = Set<UUID>()
        for (id, rect) in frames where rect.maxY > 0 && rect.minY < height {
            vis.insert(id)
        }
        onVisibleChange?(vis)

        if !isBrowsing, let top = ordered.first, let rect = frames[top.id],
           (rect.minY > 12 || rect.minY < -12), layoutSnapID != top.id {
            layoutSnapID = top.id
            var t = Transaction()
            t.animation = nil
            withTransaction(t) { proxy.scrollTo(top.id, anchor: .top) }
        }
    }

    /// 新元素插入头部后，SwiftUI 还没算完布局就 scrollTo 会滚到旧位置，
    /// 导致最新一条反而跑到视口上方。这里延后一帧再滚。
    /// 插入当帧归位：无动画、不等布局，避免"先跳错再回正"
    private func snapToTopInstantly(_ proxy: ScrollViewProxy) {
        guard let top = ordered.first else { return }
        var t = Transaction()
        t.animation = nil
        withTransaction(t) {
            proxy.scrollTo(top.id, anchor: .top)
        }
        // 极少数布局延迟的情况兜一次，仍无动画
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withTransaction(t) { proxy.scrollTo(top.id, anchor: .top) }
        }
    }

    private func snapToTop(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let top = ordered.first else { return }
        let id = top.id
        // 竖屏行更高、懒加载更晚，单次 20ms 会落空；分三次重试，后面两次不带动画
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            if animated {
                withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(id, anchor: .top) }
            } else {
                proxy.scrollTo(id, anchor: .top)
            }
        }
        for delay in [0.12, 0.32] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                proxy.scrollTo(id, anchor: .top)
            }
        }
    }

    private var divider: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)
            Text("上次会话")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.white.opacity(0.28))
                .fixedSize()
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)
        }
        .padding(.vertical, 6)
    }

    private func barColor(_ pack: String, restored: Bool = false) -> Color {
        switch pack {
        case "police":
            return restored ? Color(red: 0.42, green: 0.68, blue: 1.0).opacity(0.45) : clock.policeColor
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

    @ViewBuilder
    private func row(_ line: SubtitleLine, isCurrent: Bool) -> some View {
        let color = barColor(line.pack, restored: line.restored)
        let zhSize = baseSize * (isCurrent ? curZh : oldZh)
        let enSize = baseSize * (isCurrent ? curEn : oldEn)
        let dim: Double = isCurrent ? 1.0 : max(0.18, min(0.8, dimOpacity))

        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(color)
                .frame(width: 5)
                .padding(.vertical, 3)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tag(line.pack))
                        .font(.system(size: max(8, baseSize * 0.20), weight: .heavy))
                        .kerning(1.1)
                        .foregroundColor(color.opacity(0.85))

                    if let topic = line.group {
                        Text("· \(topic)")
                            .font(.system(size: max(8, baseSize * 0.19), weight: .medium))
                            .foregroundColor(color.opacity(0.45))
                            .lineLimit(1)
                    }

                    if line.conf > 0, !line.restored {
                        Text(String(format: "%.0f%%", line.conf * 100))
                            .font(.system(size: max(8, baseSize * 0.17), weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.22))
                            .lineLimit(1)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(line.body.isEmpty ? "（空）" : line.body)
                        .font(.system(size: zhSize, weight: isCurrent ? .bold : .regular))
                        .foregroundColor(.white.opacity(dim))
                        .fixedSize(horizontal: false, vertical: true)
                    if line.count >= 2, !line.restored {
                        Text("×\(line.count)")
                            .font(.system(size: max(9, baseSize * 0.24), weight: .bold, design: .monospaced))
                            .foregroundColor(.orange.opacity(isCurrent ? 0.95 : 0.5))
                    }
                }

                if !line.zh.isEmpty, !line.src.isEmpty {
                    Text(line.src)
                        .font(.system(size: enSize))
                        .foregroundColor(.white.opacity(dim * 0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, isCurrent ? 8 : 4)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
        .onTapGesture { onSelectLine?(line) }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isCurrent ? Color.white.opacity(0.035) : Color.clear)
        )
    }
}


/// 收集每行在滚动坐标系里的帧，用来精确判断"屏幕上正在显示哪几条"
struct RowFrameKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}
