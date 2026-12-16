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
    /// 引擎给出的匹配置信度（0–1），0 表示没有
    var conf: Double = 0
    /// 匹配票数与稀少度（诊断用）
    var votes: Int = 0
    var rarity: Double = 0
    /// 分组标签（npc 话题 / 电台频道 / 歌手），生成时算好，避免每帧查库
    var group: String? = nil

    var body: String { zh.isEmpty ? src : zh }
}
