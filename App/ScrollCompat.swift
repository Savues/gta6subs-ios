import SwiftUI

extension View {
    /// iOS 17 起把 VStack 标记为滚动目标布局（scrollPosition 需要）
    @ViewBuilder
    func scrollTargetLayoutIfAvailable() -> some View {
        if #available(iOS 17.0, *) {
            self.scrollTargetLayout()
        } else {
            self
        }
    }

    /// iOS 17 起用 scrollPosition 绑定顶部元素
    @ViewBuilder
    func scrollPositionIfAvailable(id: Binding<UUID?>) -> some View {
        if #available(iOS 17.0, *) {
            self.scrollPosition(id: id, anchor: .top)
        } else {
            self
        }
    }
}
