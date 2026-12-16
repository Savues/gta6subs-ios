import Foundation

/// 读取 npc 资源包里的 `conversations.bin`（GSCNV1），把 track 号映射到话题名。
/// 只读、可选：文件不存在或格式不符时返回空，不影响其他功能。
final class ConversationCatalog {
    static let shared = ConversationCatalog()

    private var loaded = false
    private var loading = false
    private let loadQueue = DispatchQueue(label: "gs.catalog", qos: .utility)
    private var topicNames: [String] = []
    /// acoustic_track_n → topic 下标（-1 表示无话题）
    private var trackTopic: [Int: Int] = [:]

    private init() {}

    /// 给界面用的短名。文件在后台加载，未就绪时先返回 nil（主线程绝不等 IO）
    func shortTopic(track: Int) -> String? {
        if !loaded {
            startLoading()
            return nil
        }
        return topic(track: track)
    }

    /// 启动时预热，避免第一条字幕时主线程读 1.9MB 文件
    func preload() {
        startLoading()
    }

    private func startLoading() {
        guard !loaded, !loading else { return }
        loading = true
        loadQueue.async { [weak self] in
            guard let self else { return }
            self.loadIfNeeded()
            self.loaded = true
            self.loading = false
        }
    }

    private func topic(track: Int) -> String? {
        guard let idx = trackTopic[track], idx >= 0, idx < topicNames.count else { return nil }
        return Self.shortName(topicNames[idx])
    }

    // MARK: - 解析

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true

        guard let dir = PackLocator.packs().first(where: { $0.id == "npc" })?.dir else { return }
        let url = dir.appendingPathComponent("conversations.bin")
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return }
        guard data.count > 128, data.prefix(6) == Data("GSCNV1".utf8) else { return }

        func u32(_ o: Int) -> UInt32 {
            guard o >= 0, o + 4 <= data.count else { return 0 }
            return UInt32(data[o])
                | (UInt32(data[o + 1]) << 8)
                | (UInt32(data[o + 2]) << 16)
                | (UInt32(data[o + 3]) << 24)
        }
        func u16(_ o: Int) -> UInt16 {
            guard o >= 0, o + 2 <= data.count else { return 0 }
            return UInt16(data[o]) | (UInt16(data[o + 1]) << 8)
        }

        // 头部字段偏移（CnvHeader，128 字节）：num_topics@12 / off_topics@56 /
        // off_clips@76 / off_placements@84 / off_strings@88
        let numTopics   = Int(u32(12))
        let offTopics   = Int(u32(56))
        let offClips    = Int(u32(76))
        let offPlace    = Int(u32(84))
        let offStrings  = Int(u32(88))

        guard offTopics > 0, offClips > 0, offPlace > 0, offStrings > 0,
              offStrings < data.count else { return }

        // 话题名
        var names: [String] = []
        names.reserveCapacity(numTopics)
        for i in 0..<numTopics {
            let o = offTopics + i * 8
            guard o + 8 <= data.count else { break }
            let nameOff = Int(u16(o + 6))
            let start = offStrings + nameOff
            guard start < data.count else { names.append(""); continue }
            let end = data[start...].firstIndex(of: 0) ?? data.count
            let bytes = data[start..<end]
            names.append(String(decoding: bytes, as: UTF8.self))
        }
        topicNames = names

        // clip 表：每条 28 字节，acoustic_track_n 在开头
        guard offPlace > offClips else { return }
        let clipCount = (offPlace - offClips) / 28
        var map: [Int: Int] = [:]
        map.reserveCapacity(clipCount)
        for i in 0..<clipCount {
            let o = offClips + i * 28
            guard o + 28 <= data.count else { break }
            let acousticTrackN = Int(u32(o))
            let placeBegin = Int(u32(o + 12))
            let placeCount = Int(u16(o + 24))
            guard placeCount > 0 else { continue }
            let po = offPlace + placeBegin * 8
            guard po + 2 <= data.count else { continue }
            map[acousticTrackN] = Int(u16(po))
        }
        trackTopic = map
    }

    // MARK: - 命名

    private static let zhMap: [String: String] = [
        "TOPIC_BLATHERING_ANYWHERE": "街头闲聊",
        "TOPIC_BLATHERING_ANYWHERE_MALETARGET": "男路人闲聊",
        "TOPIC_BLATHERING_ANYWHERE_FEMALETARGET": "女路人闲聊",
        "TOPIC_BLATHERING2_ANYWHERE": "街头闲聊 2",
        "TOPIC_LISTENING_AGITATED": "争执",
        "TOPIC_LISTENING_COUPLE": "情侣对话",
        "TOPIC_LISTENING_CREW_FEMALE": "女团伙",
        "TOPIC_LISTENING_CREW_MALE": "男团伙",
        "TOPIC_DANCER_LISTENING_W_PATRON": "舞女与客人",
        "TOPIC_LISTENING_GROUP": "人群闲聊",
        "TOPIC_LISTENING_NO_RESPONSE": "无人应答",
        "TOPIC_LISTENING_MOTELMEAN": "旅馆恶语",
        "TOPIC_LISTENING_BORED": "无聊搭话",
        "TOPIC_LISTENING_COOL": "闲散搭话",
        "TOPIC_LISTENING_MEAN": "刻薄对白",
        "TOPIC_LISTENING_INTRIGUED": "好奇搭话",
        "TOPIC_GANG_GUARDING_RIFF": "帮派看场",
        "TOPIC_CRIME_SCENE_HAMLET_RIFF_LOW": "案发现场"
    ]

    /// 词素表：把 TOPIC_* 拆开逐词翻译，避免出现英文标签
    private static let tokenMap: [String: String] = [
        "GROUP": "人群", "CHAT": "闲聊", "PARTYSCENE": "派对现场", "PARTY": "派对",
        "LISTENING": "搭话", "BLATHERING": "闲聊", "BLATHERING1": "闲聊", "BLATHERING2": "闲聊 2",
        "ANYWHERE": "街头", "MALE": "男", "FEMALE": "女", "MALETARGET": "男路人",
        "FEMALETARGET": "女路人", "TARGET": "对象",
        "COUPLE": "情侣", "AGITATED": "争执", "BORED": "无聊", "COOL": "闲散",
        "MEAN": "刻薄", "INTRIGUED": "好奇", "NO": "无", "RESPONSE": "应答",
        "MOTEL": "旅馆", "GANG": "帮派", "GUARDING": "看场", "RIFF": "对话",
        "CRIME": "案发", "SCENE": "现场", "HAMLET": "", "DANCER": "舞女", "PATRON": "客人",
        "SETUP": "", "LOW": "", "HIGH": "", "MID": ""
    ]

    private static func shortName(_ raw: String) -> String {
        if let zh = zhMap[raw] { return zh }
        var s = raw
        if s.hasPrefix("TOPIC_") { s.removeFirst(6) }
        var parts: [String] = []
        for tok in s.split(separator: "_").map(String.init) {
            if let zh = tokenMap[tok], !zh.isEmpty {
                if parts.last != zh { parts.append(zh) }
            }
        }
        let joined = parts.joined()
        return joined.isEmpty ? "其他对话" : joined
    }

}
