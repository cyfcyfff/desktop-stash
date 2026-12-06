import DesktopStashCore
import SwiftUI

/// 窗口根视图：在折叠小卡片与 3D 双面翻转大面板间切换，并统一承载 Sheet 与 Toast 提示
struct RootContainerView: View {
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    var onHotKeyChanged: ((HotKeyConfig) -> Void)? = nil

    var body: some View {
        ZStack(alignment: .bottom) {
            if controller.isExpanded {
                FlippableCardContainer(isFlipped: store.isFlippedToBack) {
                    ExpandedPanelView(store: store, controller: controller)
                } back: {
                    BackProfileCardView(store: store, controller: controller)
                }
                .transition(.opacity)
            } else {
                CollapsedCardView(store: store, controller: controller)
                    .transition(.opacity)
            }

            if let toast = store.toastMessage, controller.isExpanded {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.78))
                    )
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                    .padding(.bottom, 38)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: controller.isExpanded)
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
        .sheet(isPresented: $controller.isBatchOrganizePresented) {
            BatchOrganizeSheet(store: store)
        }
        .sheet(isPresented: $controller.isSettingsPresented) {
            SettingsSheet(store: store, controller: controller) { newConfig in
                onHotKeyChanged?(newConfig)
            }
        }
        .sheet(isPresented: $controller.isBackCardEditorPresented) {
            BackCardEditorSheet(store: store, controller: controller)
        }
    }
}
