import SwiftUI

/// 全屏字幕视图：黑底、大字号、居中，适合把 iPad 当副屏摆在电视旁边
struct FullScreenSubtitles: View {
    let state: EngineViewState
    @AppStorage("subtitleScale") private var scale: Double = 1.0
    @Environment(\.dismiss) private var dismiss

    private var isPolice: Bool { state.packId == "police" }

    private var baseSize: CGFloat {
        isPolice ? 52 : 38
    }

    private var accent: Color {
        if isPolice { return Color(red: 0.42, green: 0.68, blue: 1.0) }
        if state.packId == "npc" { return Color(red: 0.75, green: 0.85, blue: 0.55) }
        return Color(red: 0.98, green: 0.55, blue: 0.85)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                Spacer(minLength: 12)
                primaryBlock
                Spacer(minLength: 12)
                footer
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onTapGesture { dismiss() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(state.stateLabel == "已锁定" ? accent : Color.gray.opacity(0.6))
                .frame(width: 9, height: 9)
            Text(state.stateLabel)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white.opacity(0.9))
            Text(state.packId.uppercased())
                .font(.system(size: 12, weight: .bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(accent.opacity(0.22), in: Capsule())
                .foregroundColor(accent)
            if state.repeatCount >= 2 {
                Text("重播 ×\(state.repeatCount)")
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.22), in: Capsule())
                    .foregroundColor(.orange)
            }
            Spacer()
            Text(String(format: "%.0f dB · 置信 %.0f%%", state.levelDb, state.confidence * 100))
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.45))
        }
    }

    private var primaryBlock: some View {
        VStack(spacing: 18) {
            if !state.trackName.isEmpty {
                Text(state.trackName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
            }

            if !state.prevSubtitle.isEmpty {
                Text(state.prevSubtitle)
                    .font(.system(size: baseSize * scale * 0.46, weight: .regular))
                    .foregroundColor(.white.opacity(0.28))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
            }

            Text(state.subtitle.isEmpty ? "（等待识别…）" : state.subtitle)
                .font(.system(size: baseSize * scale, weight: .heavy))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .minimumScaleFactor(0.35)
                .frame(maxWidth: .infinity)

            if !state.nextSubtitle.isEmpty {
                Text(state.nextSubtitle)
                    .font(.system(size: baseSize * scale * 0.46, weight: .regular))
                    .foregroundColor(.white.opacity(0.28))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
            }

            if !state.sourceText.isEmpty {
                Text(state.sourceText)
                    .font(.system(size: max(14, baseSize * scale * 0.36), weight: .regular))
                    .foregroundColor(.white.opacity(0.42))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }

            if state.hasSecondary {
                VStack(spacing: 8) {
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 1)
                        .padding(.horizontal, 60)
                    if !state.secondaryTrackName.isEmpty {
                        Text(state.secondaryTrackName)
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.30))
                            .lineLimit(1)
                    }
                    Text(state.secondarySubtitle)
                        .font(.system(size: baseSize * scale * 0.58, weight: .semibold))
                        .foregroundColor(.white.opacity(0.62))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                }
                .padding(.top, 10)
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("轻点任意位置退出全屏")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.28))
            Spacer()
            Text(String(format: "%.1fs", state.position))
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.white.opacity(0.28))
        }
    }
}
