import SwiftUI

/// 顶部细电平线：一条 2pt 高的短线，填充比例跟随输入电平。
/// 放在状态栏与第一条字幕之间的空隙里，安静时几乎不可见。
struct LevelLine: View {
    @ObservedObject var engine: EngineCore
    var visible: Bool

    @State private var level: CGFloat = 0
    @State private var peak: CGFloat = 0

    private let ticker = Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()
    private let trackWidth: CGFloat = 132

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.07))
                .frame(width: trackWidth, height: 2)

            Capsule()
                .fill(Color.white.opacity(0.42))
                .frame(width: max(2, trackWidth * level), height: 2)

            // 峰值保持：一个小点，衰减比主体慢
            Circle()
                .fill(Color.white.opacity(0.55))
                .frame(width: 2.5, height: 2.5)
                .offset(x: max(0, trackWidth * peak - 1.25))
        }
        .frame(width: trackWidth, height: 4)
        .frame(maxWidth: .infinity, alignment: .center)
        .opacity(visible ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: visible)
        .allowsHitTesting(false)
        .onReceive(ticker) { _ in
            let raw = max(0, min(1, (engine.view.levelDb + 58) / 42))
            level += (CGFloat(raw) - level) * 0.35
            peak = max(peak - 0.012, level)
        }
    }
}
