import Foundation

struct RecognitionProfile: Identifiable {
    let id: Int
    let name: String
    let tier: Int32
    let votes: Int32
    let margin: Double
    let interval: Double     // 秒
}

/// 识别参数：5 档预设 + 增益/静音阈值两个滑杆，全部落 UserDefaults。
/// 默认值对齐旧版（GTA6RadioSubs）实测效果最好的一套：高敏 / 8 票 / 1.45 / 350ms / 增益 3.5 / -78dB。
enum RecognitionSettings {
    static let presets: [RecognitionProfile] = [
        RecognitionProfile(id: 0, name: "极限+", tier: 2, votes: 6, margin: 1.30, interval: 0.30),
        RecognitionProfile(id: 1, name: "高敏",  tier: 2, votes: 8, margin: 1.45, interval: 0.35),
        RecognitionProfile(id: 2, name: "均衡",  tier: 1, votes: 9, margin: 1.55, interval: 0.45),
        RecognitionProfile(id: 3, name: "省电",  tier: 0, votes: 10, margin: 1.70, interval: 0.55),
        RecognitionProfile(id: 4, name: "极省电", tier: 0, votes: 12, margin: 1.90, interval: 0.70),
    ]

    static var presetIndex: Int {
        get {
            if let v = UserDefaults.standard.object(forKey: "rec.preset") as? Int { return v }
            return 1
        }
        set { UserDefaults.standard.set(newValue, forKey: "rec.preset") }
    }

    static var micGain: Double {
        get {
            if let v = UserDefaults.standard.object(forKey: "rec.gain") as? Double { return v }
            return 3.5
        }
        set { UserDefaults.standard.set(newValue, forKey: "rec.gain") }
    }

    static var silenceDb: Double {
        get {
            if let v = UserDefaults.standard.object(forKey: "rec.silence") as? Double { return v }
            return -78
        }
        set { UserDefaults.standard.set(newValue, forKey: "rec.silence") }
    }

    static var profile: RecognitionProfile {
        presets[min(max(presetIndex, 0), presets.count - 1)]
    }

    static var summary: String {
        String(format: "%@ · %d 票 · 余量 %.2f · %.0fms · 增益 %.1f · %ddB",
               profile.name, profile.votes, profile.margin,
               profile.interval * 1000, micGain, Int(silenceDb))
    }
}
