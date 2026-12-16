import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: PackStore
    @StateObject private var engine = EngineCore()
    @StateObject private var stream = StreamController()

    @AppStorage("auto.mic") private var autoMic = true
    @AppStorage("restore.limit") private var restoreLimit = 50

    @State private var showSettings = false
    @State private var showAllHistory = false
    @State private var conversation: ConversationPayload?
    /// 字幕区实测的可见行（用于历史条去重）
    @State private var visibleIDs: Set<UUID> = []
    @AppStorage("history.expanded") private var historyExpanded = true
    /// 矮屏（横屏手机）临时收起，不改动用户保存的偏好
    @State private var forceCollapsed = false
    @State private var chromeVisible = true
    @State private var lastTouch = Date()

    private let chromeTicker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            let stageBase = min(max(geo.size.height / 15, 18), 48)
            let expandedNow = historyExpanded && !forceCollapsed
            let stripHeight = expandedNow ? min(geo.size.height * 0.26, 240) : 38

            ZStack(alignment: .bottom) {
                AppBackground()

                // 字幕区吃满可用高度；chrome 可见时让出 44pt，淡出后收到 6pt
                VStack(spacing: 0) {
                    if engine.lines.isEmpty {
                        Spacer()
                        Text(engine.demoMode ? "演示模式 · 等待第一条字幕…" : "等待识别…")
                            .font(.system(size: stageBase * 0.62, weight: .semibold))
                            .foregroundColor(.white.opacity(0.22))
                        Spacer()
                    } else {
                        SubtitleStage(lines: engine.lines, baseSize: stageBase,
                                      onSelectLine: { openConversation($0) },
                                      onVisibleChange: { ids in
                                          if ids != visibleIDs { visibleIDs = ids }
                                      },
                                      onBrowse: { showAllHistory = true })
                            .padding(.horizontal, horizontalInset(geo))
                    }
                }
                // GeometryReader 的尺寸已扣掉安全区（874 = 778 + 62 + 34），
                // 这里不能再加 safeAreaInsets.top，否则顶部会多出一条空白带
                .padding(.top, chromeVisible ? 44 : 6)
                .padding(.bottom, stripHeight)
                .animation(.easeInOut(duration: 0.34), value: chromeVisible)

                HistoryStrip(lines: engine.lines,
                             expanded: Binding(get: { expandedNow },
                                               set: { historyExpanded = $0; forceCollapsed = false }),
                             engine: engine, exclude: visibleIDs,
                             onSelect: { openConversation($0) },
                             onWake: { wake() })
                .frame(height: stripHeight)
                .sheet(item: $conversation) { payload in
                    ConversationView(payload: payload)
                }

                chromeBar(safeTop: 0)
                    .sheet(isPresented: $showAllHistory) { HistoryBrowserView() }
            }
            .onAppear {
                engine.appendAppLog("布局 尺寸=\(Int(geo.size.width))x\(Int(geo.size.height)) safeTop=\(Int(geo.safeAreaInsets.top)) safeBottom=\(Int(geo.safeAreaInsets.bottom)) L=\(Int(geo.safeAreaInsets.leading)) R=\(Int(geo.safeAreaInsets.trailing))")
            }
            .onChange(of: geo.size) { _ in
                engine.appendAppLog("旋转 尺寸=\(Int(geo.size.width))x\(Int(geo.size.height)) L=\(Int(geo.safeAreaInsets.leading)) R=\(Int(geo.safeAreaInsets.trailing))")
            }
            // 顶栏由底部历史条的标题唤出，画面里不再有点击区域
            .onReceive(chromeTicker) { _ in
                if chromeVisible, Date().timeIntervalSince(lastTouch) > 4 {
                    withAnimation(.easeInOut(duration: 0.38)) { chromeVisible = false }
                }
            }
            .onAppear {
                if geo.size.height < 500 { forceCollapsed = true }
            }
            .onChange(of: geo.size.height) { h in
                if h >= 500 { forceCollapsed = false } else { forceCollapsed = true }
            }
        }
        .overlay(alignment: .top) {
            if engine.view.running, !engine.demoMode, engine.showLossBanner {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.27, blue: 0.23))
                        .frame(width: 7, height: 7)
                    Text("音频中断")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(red: 1.0, green: 0.55, blue: 0.5))
                    Text("正在自动恢复采集")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.45))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(red: 0.5, green: 0.1, blue: 0.1).opacity(0.55), in: Capsule())
                .overlay(Capsule().stroke(Color(red: 1.0, green: 0.3, blue: 0.25).opacity(0.45), lineWidth: 1))
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.easeInOut(duration: 0.25), value: engine.view.stateLabel)
            }
        }
        .preferredColorScheme(.dark)
        // 提示系统隐藏底部 Home 指示条（iOS 16+）。系统仍会在触摸时短暂显示
        .persistentSystemOverlays(.hidden)
        // 沉浸时连状态栏一起藏起来，一碰屏幕（chrome 唤醒）就恢复
        .statusBarHidden(!chromeVisible)
        .onAppear {
            store.reload()
            stream.engine = engine
            lastTouch = Date()
            engine.restoreRecent(limit: restoreLimit)
            if autoMic, !engine.demoMode, !engine.view.running {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if autoMic, !engine.demoMode, !engine.view.running { engine.start() }
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(engine: engine, stream: stream)
                .environmentObject(store)
        }
    }

    private func openConversation(_ line: SubtitleLine) {
        // 查库（尤其警频 233 MB）必须离开主线程，否则点一下就卡住
        let pack = line.pack, track = line.track, zh = line.zh
        DispatchQueue.global(qos: .userInitiated).async {
            guard let c = engine.conversation(pack: pack, track: track) else { return }
            let heard = engine.heardStarts(pack: pack, track: track)
            DispatchQueue.main.async {
                conversation = ConversationPayload(pack: pack,
                                                   track: track,
                                                   title: c.title,
                                                   cues: c.cues,
                                                   highlight: zh,
                                                   heard: heard)
            }
        }
    }

    // MARK: - 悬浮 chrome

    /// 横屏时灵动岛/圆角占两侧；若几何宽度接近整屏，说明这些区域没被扣掉
    private func horizontalInset(_ geo: GeometryProxy) -> CGFloat {
        let screenW = UIScreen.main.bounds.width
        let side = max(geo.safeAreaInsets.leading, geo.safeAreaInsets.trailing)
        if geo.size.width >= screenW - 1, side > 0 {
            return side + 10
        }
        return 14
    }

    @ViewBuilder
    private func chromeBar(safeTop: CGFloat) -> some View {
        let expandedNow = historyExpanded && !forceCollapsed
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Circle()
                    .fill(engine.view.stateLabel == "已锁定"
                          ? Color(red: 0.37, green: 0.88, blue: 0.54)
                          : Color.white.opacity(0.25))
                    .frame(width: 6, height: 6)
                    .shadow(color: Color(red: 0.37, green: 0.88, blue: 0.54).opacity(0.6), radius: 4)

                Text(engine.view.stateLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.5))

                if !engine.view.packId.isEmpty {
                    Text(engine.view.packId.uppercased())
                        .font(.system(size: 9, weight: .heavy))
                        .kerning(0.9)
                        .foregroundColor(.white.opacity(0.30))
                }

                Spacer(minLength: 8)

                CircleIconButton(systemName: "list.bullet.rectangle") {
                    showAllHistory = true
                    wake()
                }
                CircleIconButton(systemName: "rectangle.bottomthird.inset.filled", active: expandedNow) {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        historyExpanded = !expandedNow
                        forceCollapsed = false
                    }
                    wake()
                }
                CircleIconButton(systemName: "gearshape") {
                    showSettings = true
                    wake()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .padding(.top, safeTop + 2)

            Spacer(minLength: 0)
        }
        .opacity(chromeVisible ? 1 : 0)
        .allowsHitTesting(chromeVisible)
        .animation(.easeInOut(duration: 0.3), value: chromeVisible)
    }

    private func wake() {
        lastTouch = Date()
        if !chromeVisible {
            withAnimation(.easeInOut(duration: 0.25)) { chromeVisible = true }
        }
    }
}
