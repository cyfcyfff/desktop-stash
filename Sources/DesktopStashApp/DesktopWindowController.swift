import AppKit
import DesktopStashCore
import SwiftUI

/// 支持透明无边框、自由键盘聚焦与禁用系统失焦隐藏的自定义窗口
final class DesktopStashWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 负责桌面图标层 vs 全局快捷键悬浮层切换、折叠/展开锚点几何动画及全局失焦处理
@MainActor
final class DesktopWindowController: NSObject, ObservableObject {
    @Published var isExpanded: Bool = false
    @Published var isFloatingSummoned: Bool = false
    @Published var isBatchOrganizePresented: Bool = false
    @Published var isSettingsPresented: Bool = false
    @Published var isBackCardEditorPresented: Bool = false
    @Published var isRecordingHotKey: Bool = false
    @Published var cardDescriptor: StashCardDescriptor

    let store: DesktopStashStore
    let window: DesktopStashWindow
    weak var coordinator: WorkspaceCoordinator?
    var onHotKeyUpdated: ((HotKeyConfig) -> Void)?

    private let collapsedSize = NSSize(width: 246, height: 74)
    static let defaultExpandedSize = NSSize(width: 660, height: 484)
    static let minExpandedSize = NSSize(width: 300, height: 240)
    private var keyMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var isAnimatingFrame = false

    private var desktopIconLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    init(
        store: DesktopStashStore,
        descriptor: StashCardDescriptor = StashCardDescriptor(
            id: StashCardDescriptor.defaultDesktopCardID,
            title: "桌面收纳",
            directoryPath: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true).path,
            mode: .desktopCurated,
            stateFileName: "state.json"
        ),
        coordinator: WorkspaceCoordinator? = nil
    ) {
        self.store = store
        self.cardDescriptor = descriptor
        self.coordinator = coordinator

        let initialOrigin = Self.resolvedCollapsedOrigin(
            saved: store.collapsedOrigin,
            size: collapsedSize
        )
        let initialFrame = NSRect(origin: initialOrigin, size: collapsedSize)

        let win = DesktopStashWindow(
            contentRect: initialFrame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.hidesOnDeactivate = false
        win.isReleasedWhenClosed = false
        win.acceptsMouseMovedEvents = true
        win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        self.window = win

        super.init()

        let rootView = RootContainerView(store: store, controller: self) { [weak self] newConfig in
            self?.onHotKeyUpdated?(newConfig)
        }
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        hostingController.view.layer?.cornerRadius = 18
        hostingController.view.layer?.cornerCurve = .continuous
        hostingController.view.layer?.masksToBounds = true
        win.contentViewController = hostingController

        installObservers()
        installLocalKeyMonitor()

        // 首次记录默认锚点并展示折叠胶囊；若上次锁定了图钉则直接展开贴合在桌面层（记忆正/背面状态）
        if store.collapsedOrigin == nil {
            store.collapsedOrigin = CodablePoint(x: initialOrigin.x, y: initialOrigin.y)
        }
        if store.isPinned {
            let activeScreen = Self.targetScreen(for: initialFrame, fallback: NSScreen.screens.first)
            let expandedRect = Self.expandedFrame(
                fromCollapsedOrigin: initialOrigin,
                collapsedSize: collapsedSize,
                expandedSize: currentExpandedSize(on: activeScreen),
                on: activeScreen
            )
            isExpanded = true
            win.setFrame(expandedRect, display: true)
            win.orderFrontRegardless()
        } else {
            win.orderFrontRegardless()
        }
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    // MARK: - 展开 / 收起 / 快捷键呼出

    func expand(summonFloating: Bool) {
        coordinator?.markCardActive(cardDescriptor.id)
        isFloatingSummoned = summonFloating
        window.level = summonFloating ? .floating : desktopIconLevel

        // 严格锁定当前窗口所在显示器，禁止受焦点屏幕 (NSScreen.main) 影响跳到副屏
        let liveRect = window.frame
        let activeScreen = Self.targetScreen(for: liveRect, fallback: window.screen ?? NSScreen.screens.first)

        let anchorOrigin: NSPoint
        if !isExpanded {
            let clamped = Self.clampOrigin(liveRect.origin, size: collapsedSize, on: activeScreen)
            anchorOrigin = clamped
            store.collapsedOrigin = CodablePoint(x: clamped.x, y: clamped.y)
        } else {
            anchorOrigin = Self.resolvedCollapsedOrigin(
                saved: store.collapsedOrigin,
                size: collapsedSize,
                lockedScreen: activeScreen,
                fallbackRect: liveRect
            )
        }

        let targetFrame = Self.expandedFrame(
            fromCollapsedOrigin: anchorOrigin,
            collapsedSize: collapsedSize,
            expandedSize: currentExpandedSize(on: activeScreen),
            on: activeScreen
        )

        isExpanded = true
        animateWindow(to: targetFrame)

        if summonFloating {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func collapse(animated: Bool = true) {
        QuickLookCoordinator.shared.closeIfVisible()
        isBatchOrganizePresented = false
        isSettingsPresented = false
        isBackCardEditorPresented = false
        isExpanded = false
        isFloatingSummoned = false
        window.level = desktopIconLevel

        // 收起时同样锁定当前展开面板所在的屏幕，即使因点击副屏失焦收起也不跳屏
        let liveRect = window.frame
        let activeScreen = Self.targetScreen(for: liveRect, fallback: window.screen ?? NSScreen.screens.first)
        let targetOrigin = Self.resolvedCollapsedOrigin(
            saved: store.collapsedOrigin,
            size: collapsedSize,
            lockedScreen: activeScreen,
            fallbackRect: liveRect
        )
        let targetFrame = NSRect(origin: targetOrigin, size: collapsedSize)

        if animated {
            animateWindow(to: targetFrame)
        } else {
            window.setFrame(targetFrame, display: true)
            window.invalidateShadow()
        }
    }

    func toggleFromHotKey() {
        if isExpanded && isFloatingSummoned {
            if store.isPinned {
                // 已钉住展开时，再按一次快捷键把层级归回桌面层
                isFloatingSummoned = false
                window.level = desktopIconLevel
            } else {
                collapse()
            }
        } else if isExpanded && !isFloatingSummoned {
            // 已贴在桌面展开，此时按热键把它提到前台悬浮层方便操作
            isFloatingSummoned = true
            window.level = .floating
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            expand(summonFloating: true)
        }
    }

    func summonBatchOrganize() {
        if !isExpanded {
            expand(summonFloating: true)
        } else {
            isFloatingSummoned = true
            window.level = .floating
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        isBatchOrganizePresented = true
    }

    func summonSettings() {
        if !isExpanded {
            expand(summonFloating: true)
        } else {
            isFloatingSummoned = true
            window.level = .floating
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        isSettingsPresented = true
    }

    func resetPositionToDefault() {
        let screen = Self.targetScreen(for: window.frame, fallback: window.screen ?? NSScreen.screens.first)
        guard let visible = screen?.visibleFrame else { return }

        let defaultOrigin = NSPoint(
            x: visible.maxX - collapsedSize.width - 24,
            y: visible.maxY - collapsedSize.height - 24
        )
        store.collapsedOrigin = CodablePoint(x: defaultOrigin.x, y: defaultOrigin.y)

        if isExpanded {
            let frame = Self.expandedFrame(
                fromCollapsedOrigin: defaultOrigin,
                collapsedSize: collapsedSize,
                expandedSize: currentExpandedSize(on: screen),
                on: screen
            )
            animateWindow(to: frame)
        } else {
            animateWindow(to: NSRect(origin: defaultOrigin, size: collapsedSize))
        }
        store.showToast("已将收纳盒重置到当前屏幕右上角")
    }

    func resetExpandedSizeToDefault() {
        store.expandedSize = nil
        if isExpanded {
            let liveRect = window.frame
            let activeScreen = Self.targetScreen(for: liveRect, fallback: window.screen ?? NSScreen.screens.first)
            let anchorOrigin = Self.resolvedCollapsedOrigin(
                saved: store.collapsedOrigin,
                size: collapsedSize,
                lockedScreen: activeScreen,
                fallbackRect: liveRect
            )
            let frame = Self.expandedFrame(
                fromCollapsedOrigin: anchorOrigin,
                collapsedSize: collapsedSize,
                expandedSize: currentExpandedSize(on: activeScreen),
                on: activeScreen
            )
            animateWindow(to: frame)
        }
        store.showToast("已恢复默认展开面板比例")
    }

    /// 边缘自由缩放结束时同步持久化展开宽高与折叠锚点
    func persistExpandedResize(size: NSSize) {
        store.expandedSize = CodableSize(width: size.width, height: size.height)
        persistCurrentDragOrigin()
        window.invalidateShadow()
    }

    private func currentExpandedSize(on screen: NSScreen?) -> NSSize {
        let target = screen ?? Self.targetScreen(for: window.frame, fallback: NSScreen.screens.first)
        let visible = target?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = max(Self.minExpandedSize.width, visible.width - 12)
        let maxH = max(Self.minExpandedSize.height, visible.height - 12)

        if let saved = store.expandedSize {
            return NSSize(
                width: min(max(saved.width, Self.minExpandedSize.width), maxW),
                height: min(max(saved.height, Self.minExpandedSize.height), maxH)
            )
        }
        return NSSize(
            width: min(Self.defaultExpandedSize.width, maxW),
            height: min(Self.defaultExpandedSize.height, maxH)
        )
    }

    /// 拖动窗口后同步更新折叠锚点位置（以窗口中心/交集锁定所在屏幕）
    func persistCurrentDragOrigin() {
        let currentFrame = window.frame
        let activeScreen = Self.targetScreen(for: currentFrame, fallback: window.screen ?? NSScreen.screens.first)

        if !isExpanded {
            let clamped = Self.clampOrigin(currentFrame.origin, size: collapsedSize, on: activeScreen)
            if clamped != currentFrame.origin {
                window.setFrameOrigin(clamped)
            }
            store.collapsedOrigin = CodablePoint(x: clamped.x, y: clamped.y)
        } else {
            // 展开态拖动或缩放后，推算并更新同一屏幕上的折叠角点，确保收起时不跳屏
            let visible = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let isOnRightHalf = currentFrame.midX >= visible.midX
            let newCollapsedOrigin = NSPoint(
                x: isOnRightHalf ? (currentFrame.maxX - collapsedSize.width) : currentFrame.minX,
                y: currentFrame.maxY - collapsedSize.height
            )
            let clamped = Self.clampOrigin(newCollapsedOrigin, size: collapsedSize, on: activeScreen)
            store.collapsedOrigin = CodablePoint(x: clamped.x, y: clamped.y)
        }
    }

    // MARK: - 外部操作动作（Finder / 终端 / 打开 / 剪贴板）

    func openBrowserItem(_ item: BrowserItem) {
        if FileVisibilityService.isBrowsableDirectory(item.url) {
            openInFinder(item.url)
        } else {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.open(item.url, configuration: configuration)
        }
    }

    func openInFinder(_ url: URL) {
        if FileVisibilityService.isBrowsableDirectory(url) {
            // 已设置 UF_HIDDEN 的文件夹直接通过访达打开并前置显示其内容窗口
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.open(url, configuration: configuration)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func openInTerminal(_ url: URL) {
        let dirURL = FileVisibilityService.isAnyDirectory(url) ? url : url.deletingLastPathComponent()
        guard let terminalAppURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([dirURL], withApplicationAt: terminalAppURL, configuration: configuration)
    }

    func copyPath(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url.path, forType: .string)
        store.showToast("已复制路径：\(url.path)")
    }

    func prepareForRemoval() {
        QuickLookCoordinator.shared.closeIfVisible()
        isBatchOrganizePresented = false
        isSettingsPresented = false
        isBackCardEditorPresented = false
        window.orderOut(nil)
        window.close()
    }

    // MARK: - 屏幕边界与锚点几何

    private func animateWindow(to targetFrame: NSRect) {
        isAnimatingFrame = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(targetFrame, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in
                self?.isAnimatingFrame = false
                self?.window.invalidateShadow()
            }
        }
    }

    private static func targetScreen(for rect: NSRect, fallback: NSScreen? = nil) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return fallback }
        if let idx = ScreenGeometry.bestScreenIndex(for: rect, in: screens.map(\.frame)) {
            return screens[idx]
        }
        return fallback ?? screens.first
    }

    private static func resolvedCollapsedOrigin(
        saved: CodablePoint?,
        size: NSSize,
        lockedScreen: NSScreen? = nil,
        fallbackRect: NSRect? = nil
    ) -> NSPoint {
        let primaryScreen = NSScreen.screens.first

        if let lockedScreen {
            // 已经锁定屏幕时（展开/收起/恢复大小），优先保证折叠锚点绝不逃离该屏幕
            if let saved {
                let rawRect = NSRect(x: saved.x, y: saved.y, width: size.width, height: size.height)
                if targetScreen(for: rawRect, fallback: nil) === lockedScreen {
                    return clampOrigin(rawRect.origin, size: size, on: lockedScreen)
                }
            }
            if let fallbackRect {
                let visible = lockedScreen.visibleFrame
                let isOnRightHalf = fallbackRect.midX >= visible.midX
                let derived = NSPoint(
                    x: isOnRightHalf ? (fallbackRect.maxX - size.width) : fallbackRect.minX,
                    y: fallbackRect.maxY - size.height
                )
                return clampOrigin(derived, size: size, on: lockedScreen)
            }
            let visible = lockedScreen.visibleFrame
            let defaultOrigin = NSPoint(
                x: visible.maxX - size.width - 24,
                y: visible.maxY - size.height - 24
            )
            return clampOrigin(defaultOrigin, size: size, on: lockedScreen)
        }

        // 启动初始化：优先使用 saved 坐标真实所在的屏幕；若所在外接屏已断开则回退到主屏 (screens.first)
        if let saved {
            let rawRect = NSRect(x: saved.x, y: saved.y, width: size.width, height: size.height)
            let screen = targetScreen(for: rawRect, fallback: primaryScreen)
            return clampOrigin(rawRect.origin, size: size, on: screen)
        }

        let visible = primaryScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let defaultOrigin = NSPoint(
            x: visible.maxX - size.width - 24,
            y: visible.maxY - size.height - 24
        )
        return clampOrigin(defaultOrigin, size: size, on: primaryScreen)
    }

    private static func expandedFrame(
        fromCollapsedOrigin collapsedOrigin: NSPoint,
        collapsedSize: NSSize,
        expandedSize: NSSize,
        on lockedScreen: NSScreen? = nil
    ) -> NSRect {
        let collapsedRect = NSRect(origin: collapsedOrigin, size: collapsedSize)
        let matchingScreen = lockedScreen ?? targetScreen(for: collapsedRect, fallback: NSScreen.screens.first)
        let visible = matchingScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return ScreenGeometry.expandedFrame(
            fromCollapsedRect: collapsedRect,
            expandedSize: expandedSize,
            in: visible,
            padding: 10
        )
    }

    private static func clampOrigin(_ origin: NSPoint, size: NSSize, on screen: NSScreen?) -> NSPoint {
        let visible = screen?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return ScreenGeometry.clampOrigin(origin, size: size, in: visible, padding: 10)
    }

    // MARK: - 失焦收起与全局/本地按键监听

    private func installObservers() {
        let becomeKey = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.coordinator?.markCardActive(self.cardDescriptor.id)
            }
        }

        let resignKey = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleWindowResignFocus()
            }
        }

        let resignApp = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleWindowResignFocus()
            }
        }

        observers = [becomeKey, resignKey, resignApp]
    }

    private func handleWindowResignFocus() {
        guard isExpanded, !isAnimatingFrame else { return }
        if isBatchOrganizePresented || isSettingsPresented || isBackCardEditorPresented || isRecordingHotKey || QuickLookCoordinator.shared.isPanelVisible {
            return
        }

        // 短暂延迟一帧确认不是切向本窗口内部的 Sheet/Popover
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            if self.window.isKeyWindow || self.window.attachedSheet != nil || !self.window.sheets.isEmpty {
                return
            }
            if self.isBatchOrganizePresented || self.isSettingsPresented || self.isBackCardEditorPresented || QuickLookCoordinator.shared.isPanelVisible {
                return
            }

            if self.store.isPinned {
                // 图钉锁定时仅把层级降回桌面图标层，保持展开不收起
                if self.isFloatingSummoned {
                    self.isFloatingSummoned = false
                    self.window.level = self.desktopIconLevel
                }
            } else {
                self.collapse(animated: true)
            }
        }
    }

    private func installLocalKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            guard self.window.isKeyWindow, self.isExpanded else { return event }
            if self.isBatchOrganizePresented || self.isSettingsPresented || self.isBackCardEditorPresented || self.isRecordingHotKey {
                return event
            }

            // 当前正在输入框打字时放行（除非按下 Escape 收起/清空焦点）
            let isTypingInTextField = self.window.firstResponder is NSTextView

            if event.keyCode == 53 { // Escape
                if isTypingInTextField {
                    self.window.makeFirstResponder(nil)
                    return nil
                }
                if QuickLookCoordinator.shared.isPanelVisible {
                    QuickLookCoordinator.shared.closeIfVisible()
                    return nil
                }
                if self.store.isInSubdirectory {
                    self.store.goBack()
                    return nil
                }
                if !self.store.isPinned {
                    self.collapse()
                    return nil
                }
                return event
            }

            if isTypingInTextField {
                return event
            }

            if event.keyCode == 11 && event.modifierFlags.contains(.command) { // Cmd+B -> 3D 翻转正反面
                QuickLookCoordinator.shared.closeIfVisible()
                self.store.toggleFlipSide()
                return nil
            }

            // 背面名片态不触发正面文件快捷键
            guard !self.store.isFlippedToBack else {
                return event
            }

            if event.keyCode == 49 { // Space -> QuickLook
                if let selected = self.selectedBrowserItem() {
                    QuickLookCoordinator.shared.togglePreview(for: selected.url)
                    return nil
                }
            } else if event.keyCode == 36 { // Return -> 打开或进入子目录
                if let selected = self.selectedBrowserItem() {
                    self.openBrowserItem(selected)
                    return nil
                }
            } else if event.keyCode == 51 && event.modifierFlags.contains(.command) { // Cmd+Delete -> 安全移到废纸篓（仅作用于明确选中项）
                if let selectedID = self.store.selectedBrowserItemID,
                   let selected = self.store.browserItems.first(where: { $0.id == selectedID }) {
                    QuickLookCoordinator.shared.closeIfVisible()
                    self.store.trashItem(at: selected.url)
                    return nil
                }
            }

            return event
        }
    }

    private func selectedBrowserItem() -> BrowserItem? {
        if let selectedID = store.selectedBrowserItemID {
            return store.browserItems.first(where: { $0.id == selectedID })
        }
        return store.browserItems.first
    }
}
