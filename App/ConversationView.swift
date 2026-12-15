import SwiftUI
import UIKit

struct ConversationPayload: Identifiable {
    let id = UUID()
    let pack: String
    let track: Int
    let title: String
    let cues: [SubtitleCue]
    /// 点进来的那一句（用文本匹配定位高亮）
    let highlight: String
    /// 这一段里实际听到过的句子起始时间（来自历史记录）
    var heard: Set<Double> = []
}

/// 一整段对话的回放视图：从数据库里取出该 track 的全部分句，高亮用户点的那句。
struct ConversationView: View {
    let payload: ConversationPayload
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var accent: Color {
        switch payload.pack {
        case "police": return Color(red: 0.42, green: 0.68, blue: 1.0)
        case "npc": return Color(red: 0.75, green: 0.85, blue: 0.55)
        case "radio": return Color(red: 0.96, green: 0.55, blue: 0.85)
        case "music": return Color(red: 0.71, green: 0.61, blue: 1.0)
        default: return .gray
        }
    }

    private var tag: String {
        switch payload.pack {
        case "police": return "POLICE RADIO"
        case "npc": return "NPC CHAT"
        case "radio": return "RADIO NEWS"
        case "music": return "MUSIC"
        default: return payload.pack.uppercased()
        }
    }

    private var fullText: String {
        payload.cues.map { cue in
            let zh = cue.zh
            let en = cue.src.isEmpty ? "" : "\n" + cue.src
            return zh + en
        }.joined(separator: "\n\n")
    }

    var body: some View {
        NavigationView {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        ForEach(Array(payload.cues.enumerated()), id: \.offset) { idx, cue in
                            row(idx, cue)
                                .id(idx)
                        }
                        footer
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 28)
                }
                .onAppear {
                    if let i = payload.cues.firstIndex(where: { $0.zh == payload.highlight }) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            withAnimation { proxy.scrollTo(i, anchor: .center) }
                        }
                    }
                }
            }
            .background(Color(red: 0.04, green: 0.04, blue: 0.06).ignoresSafeArea())
            .navigationTitle("完整对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text(tag)
                        .font(.system(size: 10, weight: .heavy))
                        .kerning(1)
                        .foregroundColor(accent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(payload.title.isEmpty ? "—" : payload.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))
            Text("\(payload.cues.count) 句 · \(String(format: "%.1f", duration)) 秒" +
                 (heardCount > 0 ? " · 听过 \(heardCount) 句" : ""))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.white.opacity(0.35))
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)
                .padding(.top, 6)
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private var duration: Double {
        guard let first = payload.cues.first, let last = payload.cues.last else { return 0 }
        return max(0, last.end - first.start)
    }

    private var heardCount: Int {
        payload.cues.filter { isHeard($0) }.count
    }

    private func isHeard(_ cue: SubtitleCue) -> Bool {
        payload.heard.contains { abs($0 - cue.start) < 0.05 }
    }

    private func row(_ idx: Int, _ cue: SubtitleCue) -> some View {
        let isHit = cue.zh == payload.highlight
        let heard = isHeard(cue)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(String(format: "%02d:%04.1f", Int(cue.start) / 60, cue.start.truncatingRemainder(dividingBy: 60)))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(.white.opacity(0.22))
                if heard {
                    Circle()
                        .fill(accent.opacity(0.9))
                        .frame(width: 4, height: 4)
                }
                if isHit {
                    Text("点开的这句")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(accent.opacity(0.25), in: Capsule())
                        .foregroundColor(accent)
                }
            }
            if !cue.zh.isEmpty {
                Text(cue.zh)
                    .font(.system(size: 15, weight: isHit ? .semibold : .regular))
                    .foregroundColor(.white.opacity(heard ? 0.92 : 0.42))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !cue.src.isEmpty, !cue.zh.isEmpty {
                Text(cue.src)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(heard ? 0.52 : 0.24))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHit ? accent.opacity(0.10) : Color.clear)
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.04)).frame(height: 0.5)
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Button {
                UIPasteboard.general.string = fullText
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
            } label: {
                Label(copied ? "已复制" : "复制全文", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundColor(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            .padding(.top, 18)

            Text("这段字幕来自游戏内音频指纹库，不是实时识别结果。")
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.25))
        }
    }
}
