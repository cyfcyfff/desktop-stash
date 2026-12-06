import AppKit
import DesktopStashCore
import SwiftUI

@main
@MainActor
final class DesktopStashAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var coordinator: WorkspaceCoordinator!
    private var statusItem: NSStatusItem!

    static func main() {
        let app = NSApplication.shared
        let delegate = DesktopStashAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 轻量菜单栏常驻模式：隐藏底部 Dock 图标
        NSApp.setActivationPolicy(.accessory)

        coordinator = WorkspaceCoordinator()
        setupStatusBarMenu()
    }

    /// 当后台常驻期间再次双击 .app 或从 Spotlight 打开时，直接展开最近活跃的收纳卡片
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let active = coordinator.activeSession {
            active.windowController.expand(summonFloating: true)
        }
        return true
    }

    // MARK: - 顶部菜单栏与多卡片控制

    private func setupStatusBarMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "archivebox.fill", accessibilityDescription: "桌面收纳")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "桌面收纳 · 多卡片无损整理工具"
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let primaryStore = coordinator.primaryDesktopStore
        let hotKeyString = primaryStore?.hotKey.displayString ?? HotKeyConfig.defaultConfig.displayString

        let headerTitle = "桌面收纳 · 共 \(coordinator.sessions.count) 张桌面卡片"
        let headerItem = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let createCardItem = NSMenuItem(title: "+ 新建自定义路径收纳卡片...", action: #selector(handleCreateCustomCard), keyEquivalent: "n")
        createCardItem.target = self
        menu.addItem(createCardItem)

        menu.addItem(.separator())

        // 列出桌面全部卡片，点击直接展开并定位到该卡片
        for session in coordinator.sessions {
            let desc = session.windowController.cardDescriptor
            let modeBadge = desc.mode == .desktopCurated ? "桌面主卡" : desc.abbreviatedPath
            let title = "\(desc.title)（\(session.store.items.count) 项 · \(modeBadge)）"
            let item = NSMenuItem(title: title, action: #selector(handleSelectCard(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = desc.id.uuidString
            if session.id == coordinator.lastActiveCardID {
                item.state = .on
            }
            if let icon = NSImage(systemSymbolName: desc.iconName, accessibilityDescription: desc.title) {
                icon.isTemplate = true
                item.image = icon
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let toggleActiveTitle: String
        if let active = coordinator.activeSession, active.windowController.isExpanded {
            toggleActiveTitle = "收起「\(active.windowController.cardDescriptor.title)」"
        } else {
            toggleActiveTitle = "呼出当前卡片 (\(hotKeyString))"
        }
        let toggleItem = NSMenuItem(title: toggleActiveTitle, action: #selector(handleToggleActiveCard), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        if coordinator.sessions.count > 1 {
            let expandAllItem = NSMenuItem(title: "展开全部桌面卡片", action: #selector(handleExpandAllCards), keyEquivalent: "")
            expandAllItem.target = self
            menu.addItem(expandAllItem)

            let collapseAllItem = NSMenuItem(title: "收起未钉住卡片", action: #selector(handleCollapseAllCards), keyEquivalent: "")
            collapseAllItem.target = self
            menu.addItem(collapseAllItem)
        }

        if let primarySession = coordinator.primaryDesktopSession {
            menu.addItem(.separator())

            let organizeItem = NSMenuItem(title: "批量分组整理桌面项...", action: #selector(handleBatchOrganize), keyEquivalent: "")
            organizeItem.target = self
            menu.addItem(organizeItem)

            let tempRevealItem = NSMenuItem(title: "在桌面壁纸显示原生图标", action: #selector(handleToggleTemporaryReveal), keyEquivalent: "")
            tempRevealItem.target = self
            tempRevealItem.state = primarySession.store.isTemporaryReveal ? .on : .off
            menu.addItem(tempRevealItem)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "当前卡片设置与外观...", action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let resetPosItem = NSMenuItem(title: "重置当前卡片位置到右上角", action: #selector(handleResetPosition), keyEquivalent: "")
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        if coordinator.primaryDesktopStore != nil {
            menu.addItem(.separator())

            let restoreAllItem = NSMenuItem(title: "恢复桌面壁纸原生图标", action: #selector(handleRestoreAll), keyEquivalent: "")
            restoreAllItem.target = self
            menu.addItem(restoreAllItem)

            let restoreAndQuitItem = NSMenuItem(title: "恢复桌面壁纸图标并退出", action: #selector(handleRestoreAllAndQuit), keyEquivalent: "")
            restoreAndQuitItem.target = self
            menu.addItem(restoreAndQuitItem)
        }

        menu.addItem(.separator())

        let quitKeepCleanItem = NSMenuItem(title: "退出（保持壁纸整洁）", action: #selector(handleQuitKeepingStash), keyEquivalent: "q")
        quitKeepCleanItem.target = self
        menu.addItem(quitKeepCleanItem)
    }

    @objc private func handleCreateCustomCard() {
        coordinator.openCreateCardWindow()
    }

    @objc private func handleSelectCard(_ sender: NSMenuItem) {
        guard let uuidString = sender.representedObject as? String,
              let cardID = UUID(uuidString: uuidString) else {
            return
        }
        coordinator.focusOrExpandCard(id: cardID)
    }

    @objc private func handleToggleActiveCard() {
        guard let active = coordinator.activeSession else { return }
        if active.windowController.isExpanded {
            active.windowController.collapse()
        } else {
            active.windowController.expand(summonFloating: true)
        }
    }

    @objc private func handleExpandAllCards() {
        coordinator.expandAllCards()
    }

    @objc private func handleCollapseAllCards() {
        coordinator.collapseUnpinnedCards()
    }

    @objc private func handleBatchOrganize() {
        coordinator.primaryDesktopSession?.windowController.summonBatchOrganize()
    }

    @objc private func handleResetPosition() {
        coordinator.activeSession?.windowController.resetPositionToDefault()
    }

    @objc private func handleToggleTemporaryReveal() {
        guard let store = coordinator.primaryDesktopStore else { return }
        store.setTemporaryReveal(!store.isTemporaryReveal)
    }

    @objc private func handleOpenSettings() {
        coordinator.activeSession?.windowController.summonSettings()
    }

    @objc private func handleRestoreAll() {
        guard let store = coordinator.primaryDesktopStore else { return }
        store.restoreAllToDesktop()
    }

    @objc private func handleRestoreAllAndQuit() {
        coordinator.primaryDesktopStore?.restoreDesktopIconsForQuit()
        NSApp.terminate(nil)
    }

    @objc private func handleQuitKeepingStash() {
        NSApp.terminate(nil)
    }
}
