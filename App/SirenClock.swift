import SwiftUI
import Combine

/// 全局警灯相位：每秒翻转一次，字幕区和底部历史共用，保证同步。
final class SirenClock: ObservableObject {
    static let shared = SirenClock()

    @Published private(set) var red = true

    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.red.toggle()
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    var policeColor: Color {
        red ? Color(red: 1.0, green: 0.27, blue: 0.23)
            : Color(red: 0.04, green: 0.52, blue: 1.0)
    }
}
