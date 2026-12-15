import SwiftUI

/// 可滚动的实时字幕列表：默认跟随最新一条；手指上滑进入浏览，停手 N 秒后自动回到底部。
/// 识别与落盘不依赖这个视图，浏览期间新字幕照常进入列表和历史文件。
struct LiveSubtitleView: View {
    let lines: [SubtitleLine]
    var baseSize: CGFloat
    var visibleRows: CGFloat = 3
    var isFullScreen: Bool = false

    @AppStorage("subtitleScale") private var scale: Double = 1.0
    @AppStorage("enScale") private var enScale: Double = 0.52
    @AppStorage("dimOpacity") private var dimOpacity: Double = 0.38
    @AppStorage("returnDelay") private var returnDelay: Double = 3.0

    @State private var browsingUntil: Date = .distantPast
    @State private var lastAutoCount = 0

    private let ticker = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    private var isBrowsing: Bool { browsingUntil > Date() }

    private var fontSize: CGFloat {
        baseSize * CGFloat(min(max(scale, 0.6), 2.0))
    }

    private var rowHeight: CGFloat {
        fontSize * CGFloat(1.0 + enScale) + 12
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(lines) { line in
                        row(line, isLast: line.id == lines.last?.id)
                            .id(line.id)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: rowHeight * visibleRows)
            .simultaneousGesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { _ in
                        browsingUntil = Date().addingTimeInterval(returnDelay)
                    }
            )
            .onChange(of: lines.count) { count in
                guard !isBrowsing, count > lastAutoCount, let last = lines.last else { return }
                lastAutoCount = count
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onReceive(ticker) { _ in
                guard !isBrowsing, let last = lines.last, lastAutoCount != lines.count else { return }
                lastAutoCount = lines.count
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onAppear {
                lastAutoCount = lines.count
                if let last = lines.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .overlay(alignment: .top) {
                if isBrowsing {
                    Text("浏览中 · 停手 \(Int(returnDelay)) 秒后回到最新")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundColor(.white.opacity(0.6))
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ line: SubtitleLine, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(line.body.isEmpty ? "（空）" : line.body)
                    .font(.system(size: fontSize, weight: isLast ? .bold : .regular))
                    .foregroundColor(.white.opacity(isLast ? 1.0 : dimOpacity))
                    .fixedSize(horizontal: false, vertical: true)
                if line.count >= 2 {
                    Text("×\(line.count)")
                        .font(.system(size: max(9, fontSize * 0.28), weight: .bold, design: .monospaced))
                        .foregroundColor(.orange.opacity(isLast ? 0.95 : 0.5))
                }
            }
            if !line.zh.isEmpty, !line.src.isEmpty {
                Text(line.src)
                    .font(.system(size: fontSize * CGFloat(enScale), weight: .regular))
                    .foregroundColor(.white.opacity(isLast ? 0.55 : dimOpacity * 0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
