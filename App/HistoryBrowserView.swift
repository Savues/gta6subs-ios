import SwiftUI

struct HistoryEntry: Identifiable {
    let id = UUID()
    let ts: String
    let time: String
    let pack: String
    let zh: String
    let src: String
    let n: Int
}

/// 全部历史字幕汇总：读取 Documents/subtitle-history-*.jsonl，按天分组。
struct HistoryBrowserView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var days: [(day: String, items: [HistoryEntry])] = []
    @State private var loading = true
    @State private var total = 0
    @State private var error: String = ""

    var body: some View {
        NavigationView {
            Group {
                if loading {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在读取历史…")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if days.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 34))
                            .foregroundColor(.secondary)
                        Text(error.isEmpty ? "还没有历史字幕" : error)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(days, id: \.day) { section in
                            Section(header: Text("\(section.day) · \(section.items.count) 条")) {
                                ForEach(section.items) { e in
                                    row(e)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(total > 0 ? "字幕历史 · \(total)" : "字幕历史")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onAppear(perform: load)
    }

    private func row(_ e: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(e.time)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
                Text(e.pack.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
                    .foregroundColor(.secondary)
                if e.n >= 2 {
                    Text("×\(e.n)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.orange)
                }
                Spacer()
            }
            if !e.zh.isEmpty {
                Text(e.zh)
                    .font(.system(size: 14))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !e.src.isEmpty, !e.zh.isEmpty {
                Text(e.src)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let files = ((try? fm.contentsOfDirectory(at: docs,
                                                      includingPropertiesForKeys: nil,
                                                      options: [.skipsHiddenFiles])) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("subtitle-history-") && $0.pathExtension == "jsonl" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }

            var out: [(String, [HistoryEntry])] = []
            var count = 0
            let limit = 6000

            for file in files {
                guard count < limit else { break }
                let day = file.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "subtitle-history-", with: "")
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                var items: [HistoryEntry] = []
                for line in text.split(separator: "\n").reversed() {
                    guard count < limit else { break }
                    guard let data = line.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                    let ts = (obj["ts"] as? String) ?? ""
                    let time = ts.count >= 19 ? String(ts.dropFirst(11).prefix(8)) : ""
                    items.append(HistoryEntry(ts: ts,
                                              time: time,
                                              pack: (obj["pack"] as? String) ?? "",
                                              zh: (obj["zh"] as? String) ?? "",
                                              src: (obj["src"] as? String) ?? "",
                                              n: (obj["n"] as? Int) ?? 1))
                    count += 1
                }
                if !items.isEmpty { out.append((day, items)) }
            }

            DispatchQueue.main.async {
                days = out
                total = count
                loading = false
            }
        }
    }
}
