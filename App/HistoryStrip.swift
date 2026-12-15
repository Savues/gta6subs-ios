import SwiftUI

/// 屏幕底部常驻的历史条：宽屏自动分栏，点击手柄或按钮收起。
struct HistoryStrip: View {
    let lines: [SubtitleLine]
    @Binding var expanded: Bool
    @State private var showAll = false
    @ObservedObject private var clock = SirenClock.shared

    private var ordered: [SubtitleLine] { Array(lines.reversed()) }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Capsule()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 36, height: 3)
                    Spacer()
                    Text("历史 \(lines.count)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.32))
                    Button {
                        showAll = true
                    } label: {
                        Text("全部")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color(red: 0.6, green: 0.78, blue: 1.0).opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    Image(systemName: expanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white.opacity(0.3))
                    Spacer()
                    Color.clear.frame(width: 36, height: 3)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)],
                              alignment: .leading, spacing: 0) {
                        ForEach(ordered) { line in
                            entry(line)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showAll) { HistoryBrowserView() }
        .background(StripBackground())
        .overlay(alignment: .top) { Divider().overlay(Color.white.opacity(0.08)) }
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
