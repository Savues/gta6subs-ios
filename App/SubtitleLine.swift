import Foundation

/// 一行已识别的字幕（中英成对），用于滚动历史与全屏显示。
struct SubtitleLine: Identifiable, Equatable {
    let id = UUID()
    let pack: String
    let track: Int
    let zh: String
    let src: String
    let at: Date
    let count: Int

    var body: String { zh.isEmpty ? src : zh }
}
