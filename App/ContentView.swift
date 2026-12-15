import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: PackStore
    @StateObject private var engine = EngineCore()
    @StateObject private var stream = StreamController()

    @State private var showSettings = false
    @State private var showFullScreen = false
    @State private var historyExpanded = true

    var body: some View {
        GeometryReader { geo in
            let stageBase = min(max(geo.size.height / 15, 18), 48)
            let stripHeight = historyExpanded ? min(geo.size.height * 0.26, 240) : 38

            ZStack(alignment: .bottom) {
                background

                VStack(spacing: 0) {
                    // 状态只占一行极小空间
                    HStack(spacing: 7) {
                        Circle()
                            .fill(engine.view.stateLabel == "已锁定" ? Color(red: 0.37, green: 0.88, blue: 0.54)
                                                                    : Color.white.opacity(0.25))
                            .frame(width: 6, height: 6)
                        Text(engine.view.stateLabel)
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.38))
                        if !engine.view.packId.isEmpty {
                            Text(engine.view.packId.uppercased())
                                .font(.system(size: 9, weight: .heavy))
                                .kerning(0.9)
                                .foregroundColor(.white.opacity(0.30))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, geo.safeAreaInsets.top + 6)

                    if engine.lines.isEmpty {
                        Spacer()
                        Text("等待识别…")
                            .font(.system(size: stageBase * 0.7, weight: .semibold))
                            .foregroundColor(.white.opacity(0.22))
                        Spacer()
                    } else {
                        SubtitleStage(lines: engine.lines, baseSize: stageBase)
                            .padding(.horizontal, 14)
                    }
                }
                .padding(.bottom, stripHeight)

                HistoryStrip(lines: engine.lines, expanded: $historyExpanded)
                    .frame(height: stripHeight)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 8) {
                    CircleIconButton(systemName: "rectangle.expand.vertical") { showFullScreen = true }
                    CircleIconButton(systemName: "clock.arrow.circlepath", active: historyExpanded) {
                        withAnimation(.easeInOut(duration: 0.22)) { historyExpanded.toggle() }
                    }
                    CircleIconButton(systemName: "gearshape") { showSettings = true }
                }
                .padding(.trailing, 14)
                .padding(.top, geo.safeAreaInsets.top + 2)
            }
            .onAppear {
                if geo.size.height < 500 { historyExpanded = false }
            }
            .onChange(of: geo.size.height) { h in
                if h < 500, historyExpanded { historyExpanded = false }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .onAppear {
            store.reload()
            stream.engine = engine
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(engine: engine, stream: stream)
                .environmentObject(store)
        }
        .fullScreenCover(isPresented: $showFullScreen) {
            FullScreenSubtitles(state: engine.view, lines: engine.lines)
        }
    }

    private var background: some View {
        ZStack {
            Color(red: 0.03, green: 0.03, blue: 0.05)
            RadialGradient(colors: [Color(red: 0.42, green: 0.68, blue: 1.0).opacity(0.10), .clear],
                           center: .init(x: 0.25, y: -0.1), startRadius: 0, endRadius: 700)
            RadialGradient(colors: [Color(red: 0.96, green: 0.55, blue: 0.85).opacity(0.07), .clear],
                           center: .init(x: 1.1, y: 1.3), startRadius: 0, endRadius: 620)
        }
        .ignoresSafeArea()
    }
}
