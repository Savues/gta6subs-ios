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
    /// 是否为启动时从历史文件恢复的旧记录（不做警灯动画、不显示 ×N）
    var restored: Bool = false

    var body: String { zh.isEmpty ? src : zh }
}
