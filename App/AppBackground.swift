import SwiftUI

/// 背景模式：0=纯黑（OLED 省电）1=极暗灰 2=渐变（默认）
struct AppBackground: View {
    @AppStorage("bg.mode") private var mode: Int = 2

    var body: some View {
        ZStack {
            switch mode {
            case 0:
                Color.black
            case 1:
                Color(red: 0.035, green: 0.035, blue: 0.043)
            default:
                Color(red: 0.03, green: 0.03, blue: 0.05)
                RadialGradient(colors: [Color(red: 0.42, green: 0.68, blue: 1.0).opacity(0.10), .clear],
                               center: UnitPoint(x: 0.25, y: -0.1),
                               startRadius: 0, endRadius: 700)
                RadialGradient(colors: [Color(red: 0.96, green: 0.55, blue: 0.85).opacity(0.07), .clear],
                               center: UnitPoint(x: 1.1, y: 1.3),
                               startRadius: 0, endRadius: 620)
            }
        }
        .ignoresSafeArea()
    }
}

/// 底部历史条底色（跟随背景模式）
struct StripBackground: View {
    @AppStorage("bg.mode") private var mode: Int = 2
    var body: some View {
        (mode == 0 ? Color.black : Color(red: 0.05, green: 0.055, blue: 0.08))
            .ignoresSafeArea()
    }
}
