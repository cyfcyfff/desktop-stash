import AppKit
import DesktopStashCore
import SwiftUI

extension CardAccentTheme {
    var swiftUIColor: Color {
        switch self {
        case .blue: return .blue
        case .indigo: return .indigo
        case .teal: return .teal
        case .green: return .green
        case .orange: return .orange
        case .pink: return .pink
        case .purple: return .purple
        }
    }
}

/// 单张桌面卡片的运行态会话（状态仓库 + 独立桌面窗口控制器）
@MainActor
final class CardSession: Identifiable {
    let id: UUID
    let store: DesktopStashStore
    let windowController: DesktopWindowController

    init(descriptor: StashCardDescriptor, store: DesktopStashStore, windowController: DesktopWindowController) {
        self.id = descriptor.id
        self.store = store
        self.windowController = windowController
    }
}

/// 统一管理所有桌面卡片（主桌面卡 + 任意数量的自定义目录映射卡片）的生命周期、全局快捷键与新建窗口
@MainActor
final class WorkspaceCoordinator: ObservableObject {
    @Published private(set) var sessions: [CardSession] = []
    @Published private(set) var lastActiveCardID: UUID

    let registry: CardRegistryStore
    private var hotKeyManager: GlobalHotKeyManager!
    private var createCardWindowController: CreateCardWindowController?

    init() {
        let registryStore = CardRegistryStore()
        self.registry = registryStore
        self.lastActiveCardID = registryStore.cards.first?.id ?? StashCardDescriptor.defaultDesktopCardID

        for card in registryStore.cards {
            let session = makeSession(for: card)
            sessions.append(session)
        }

        let initialHotKey = primaryDesktopStore?.hotKey ?? .defaultConfig
        self.hotKeyManager = GlobalHotKeyManager(config: initialHotKey) { [weak self] in
            self?.toggleActiveCardFromHotKey()
        }
    }

    var primaryDesktopSession: CardSession? {
        sessions.first(where: { $0.windowController.cardDescriptor.mode == .desktopCurated }) ?? sessions.first
    }

    var primaryDesktopStore: DesktopStashStore? {
        primaryDesktopSession?.store
    }

    var activeSession: CardSession? {
        sessions.first(where: { $0.id == lastActiveCardID }) ?? primaryDesktopSession
    }

    func markCardActive(_ cardID: UUID) {
        guard sessions.contains(where: { $0.id == cardID }) else { return }
        lastActiveCardID = cardID
    }

    func toggleActiveCardFromHotKey() {
        activeSession?.windowController.toggleFromHotKey()
    }

    func updateGlobalHotKey(_ newConfig: HotKeyConfig) {
        hotKeyManager.updateHotKey(newConfig)
    }

    func focusOrExpandCard(id: UUID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        lastActiveCardID = id
        session.windowController.expand(summonFloating: true)
    }

    func expandAllCards() {
        for session in sessions {
            session.windowController.expand(summonFloating: true)
        }
    }

    func collapseUnpinnedCards() {
        for session in sessions where session.windowController.isExpanded && !session.store.isPinned {
            session.windowController.collapse()
        }
    }

    func openCreateCardWindow() {
        if createCardWindowController == nil {
            createCardWindowController = CreateCardWindowController(coordinator: self)
        }
        createCardWindowController?.showWindowCentered()
    }

    func createDirectoryCard(
        directoryURL: URL,
        title: String,
        accentTheme: CardAccentTheme,
        iconName: String
    ) {
        let result = registry.addDirectoryCard(
            directoryURL: directoryURL,
            title: title,
            accentTheme: accentTheme,
            iconName: iconName
        )

        switch result {
        case .failure(.directoryDoesNotExist):
            primaryDesktopStore?.showToast("所选文件夹不存在或无法访问")
        case .failure(.duplicateDirectory(let existing)):
            focusOrExpandCard(id: existing.id)
            if let existingSession = sessions.first(where: { $0.id == existing.id }) {
                existingSession.store.showToast("该路径已绑定在「\(existing.title)」卡片中")
            }
        case .success(let descriptor):
            let origin = nextNonOverlappingOrigin()
            let store = DesktopStashStore(
                desktopURL: descriptor.directoryURL,
                stateFileURL: registry.stateFileURL(for: descriptor),
                cardMode: .directoryMirror,
                enableWatcher: true
            )
            store.collapsedOrigin = origin
            let controller = DesktopWindowController(
                store: store,
                descriptor: descriptor,
                coordinator: self
            )
            let session = CardSession(descriptor: descriptor, store: store, windowController: controller)
            sessions.append(session)
            lastActiveCardID = descriptor.id
            controller.expand(summonFloating: true)
            store.showToast("已创建桌面收纳卡「\(descriptor.title)」（原路径不改动）")
        }
    }

    func updateCardDescriptor(_ updated: StashCardDescriptor) {
        registry.updateCard(updated)
        if let session = sessions.first(where: { $0.id == updated.id }) {
            session.windowController.cardDescriptor = updated
        }
    }

    /// 从桌面移除自定义路径卡片（仅移除桌面卡片视图配置，原目录及文件 100% 完好）
    func removeCard(id: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        let target = sessions[idx]
        guard target.windowController.cardDescriptor.mode == .directoryMirror else { return }

        target.store.cleanupBackCardAssets()
        target.windowController.prepareForRemoval()
        sessions.remove(at: idx)
        _ = registry.removeCard(id: id)

        if lastActiveCardID == id {
            lastActiveCardID = primaryDesktopSession?.id ?? sessions.first?.id ?? StashCardDescriptor.defaultDesktopCardID
        }
        primaryDesktopStore?.showToast("已移除桌面卡片「\(target.windowController.cardDescriptor.title)」（原文件夹不受影响）")
    }

    // MARK: - 内部构建与错位布局计算

    private func makeSession(for descriptor: StashCardDescriptor) -> CardSession {
        let store = DesktopStashStore(
            desktopURL: descriptor.directoryURL,
            stateFileURL: registry.stateFileURL(for: descriptor),
            cardMode: descriptor.mode,
            manageSystemDesktopIcons: (descriptor.mode == .desktopCurated),
            enableWatcher: true
        )
        let controller = DesktopWindowController(
            store: store,
            descriptor: descriptor,
            coordinator: self
        )
        controller.onHotKeyUpdated = { [weak self] newConfig in
            self?.updateGlobalHotKey(newConfig)
        }
        return CardSession(descriptor: descriptor, store: store, windowController: controller)
    }

    /// 为新生成的卡片计算一个不与现有桌面卡片重叠的优雅初始位置
    private func nextNonOverlappingOrigin() -> CodablePoint {
        let primaryScreen = NSScreen.screens.first
        let visible = primaryScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let cardSize = NSSize(width: 246, height: 74)
        let existingRects = sessions.map { session in
            let pt = session.store.collapsedOrigin
            let origin = pt.map { NSPoint(x: $0.x, y: $0.y) } ?? session.windowController.window.frame.origin
            return NSRect(origin: origin, size: cardSize)
        }

        // 从右上角向下按列排列寻找不重叠的槽位
        let startX = visible.maxX - cardSize.width - 24
        let startY = visible.maxY - cardSize.height - 24
        let stepY: CGFloat = 88
        let stepX: CGFloat = 264

        var col = 0
        while col < 4 {
            let x = startX - CGFloat(col) * stepX
            if x < visible.minX + 16 { break }

            var row = 0
            while true {
                let y = startY - CGFloat(row) * stepY
                if y < visible.minY + 16 { break }
                let candidate = NSRect(x: x, y: y, width: cardSize.width, height: cardSize.height)
                let overlaps = existingRects.contains { $0.insetBy(dx: -8, dy: -8).intersects(candidate) }
                if !overlaps {
                    return CodablePoint(x: x, y: y)
                }
                row += 1
            }
            col += 1
        }

        return CodablePoint(x: max(visible.minX + 24, startX - 28), y: max(visible.minY + 24, startY - 88))
    }
}
