import SwiftUI

/// 顶部声波：chrome 淡出后出现的一排细柱，随输入电平起伏。
/// 独立成 View，避免 10 Hz 刷新带着整页重绘。
struct AudioMeter: View {
    @ObservedObject var engine: EngineCore
    var safeTop: CGFloat
    var visible: Bool

    @State private var levels: [CGFloat] = Array(repeating: 0, count: 44)

    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                if engine.view.stateLabel != "已锁定" {
                    Text("\(engine.view.stateLabel) · \(Int(engine.view.levelDb)) dB")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.30))
                }
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(levels.indices, id: \.self) { i in
                        Capsule()
                            .fill(Color.white.opacity(0.14 + Double(levels[i]) * 0.34))
                            .frame(width: 2, height: 2 + levels[i] * 12)
                    }
                }
                .frame(height: 16, alignment: .bottom)
            }
            .padding(.horizontal, 16)
            .padding(.top, safeTop + 6)
            Spacer(minLength: 0)
        }
        .opacity(visible ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: visible)
        .allowsHitTesting(false)
        .onReceive(ticker) { _ in
            let v = max(0, min(1, (engine.view.levelDb + 60) / 45))
            levels.removeFirst()
            levels.append(CGFloat(v))
        }
    }
}
