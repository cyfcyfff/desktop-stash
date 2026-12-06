import AppKit
import Carbon
import DesktopStashCore
import ServiceManagement
import SwiftUI

/// 应用偏好设置：全局呼出快捷键录制、自动收纳规则、开机自启与一键安全还原
struct SettingsSheet: View {
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    let onHotKeyChanged: (HotKeyConfig) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isLaunchAtLoginEnabled = false
    @State private var launchAtLoginHint: String? = nil
    @State private var isConfirmRestoreAlertPresented = false
    @State private var isConfirmRemoveCardPresented = false
    @State private var editedTitle: String = ""
    @State private var editedTheme: CardAccentTheme = .blue
    @State private var editedIcon: String = "archivebox.fill"

    private let iconOptions = [
        "archivebox.fill",
        "folder.fill",
        "arrow.down.circle.fill",
        "doc.text.fill",
        "terminal.fill",
        "tray.full.fill",
        "star.fill",
        "flask.fill"
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("卡片设置 · \(controller.cardDescriptor.title)")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("完成") {
                    applyAppearanceChanges()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            Form {
                Section("卡片外观与路径") {
                    TextField("卡片标题", text: $editedTitle)
                        .onChange(of: editedTitle) { _, _ in
                            applyAppearanceChanges()
                        }

                    HStack(spacing: 8) {
                        Text("主题色")
                        Spacer()
                        ForEach(CardAccentTheme.allCases, id: \.self) { theme in
                            Circle()
                                .fill(theme.swiftUIColor)
                                .frame(width: 17, height: 17)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: editedTheme == theme ? 2 : 0)
                                )
                                .onTapGesture {
                                    editedTheme = theme
                                    applyAppearanceChanges()
                                }
                        }
                    }

                    HStack(spacing: 6) {
                        Text("图标")
                        Spacer()
                        ForEach(iconOptions, id: \.self) { icon in
                            let active = editedIcon == icon
                            Button {
                                editedIcon = icon
                                applyAppearanceChanges()
                            } label: {
                                Image(systemName: icon)
                                    .font(.system(size: 12))
                                    .foregroundStyle(active ? .white : .secondary)
                                    .frame(width: 26, height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(active ? editedTheme.swiftUIColor : Color.primary.opacity(0.07))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        Text("绑定目录")
                        Spacer()
                        Text(controller.cardDescriptor.abbreviatedPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("访达打开") {
                            controller.openInFinder(controller.cardDescriptor.directoryURL)
                        }
                        .controlSize(.small)
                    }
                }

                if controller.cardDescriptor.mode == .desktopCurated {
                    Section("呼出快捷键与开机行为") {
                        HStack {
                            Text("全局呼出收纳盒")
                            Spacer()
                            HotKeyRecorderButton(
                                hotKey: store.hotKey,
                                isRecording: $controller.isRecordingHotKey
                            ) { newConfig in
                                store.updateHotKey(newConfig)
                                onHotKeyChanged(newConfig)
                            }
                            Button("恢复默认") {
                                let def = HotKeyConfig.defaultConfig
                                store.updateHotKey(def)
                                onHotKeyChanged(def)
                            }
                            .controlSize(.small)
                        }

                        HStack {
                            Text("开机自动启动")
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { isLaunchAtLoginEnabled },
                                set: { toggleLaunchAtLogin($0) }
                            ))
                            .labelsHidden()
                        }
                        if let launchAtLoginHint {
                            Text(launchAtLoginHint)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section("桌面壁纸显示规则") {
                        Toggle("在桌面壁纸上显示原生桌面图标", isOn: Binding(
                            get: { store.isTemporaryReveal },
                            set: { store.setTemporaryReveal($0) }
                        ))
                        Text("关闭时仅隐藏桌面壁纸层的杂乱图标；访达的「桌面」目录及所有软件文件弹窗始终原原本本显示全部文件。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Section("安全与布局管理") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("元数据路径：\(store.stateFileURL.path)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)

                        HStack(spacing: 8) {
                            Button("重置位置") {
                                controller.resetPositionToDefault()
                            }

                            Button("恢复默认大小") {
                                controller.resetExpandedSizeToDefault()
                            }

                            Spacer()

                            if controller.cardDescriptor.mode == .desktopCurated {
                                Button("恢复壁纸原生图标") {
                                    isConfirmRestoreAlertPresented = true
                                }
                            } else {
                                Button("从桌面移除此卡片", role: .destructive) {
                                    isConfirmRemoveCardPresented = true
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 500, height: controller.cardDescriptor.mode == .desktopCurated ? 450 : 370)
        .onAppear {
            editedTitle = controller.cardDescriptor.title
            editedTheme = controller.cardDescriptor.accentTheme
            editedIcon = controller.cardDescriptor.iconName
            refreshLaunchAtLoginStatus()
        }
        .alert("确认在桌面壁纸上恢复显示原生图标？", isPresented: $isConfirmRestoreAlertPresented) {
            Button("取消", role: .cancel) {}
            Button("立即显示") {
                store.restoreAllToDesktop()
            }
        } message: {
            Text("原生图标将重新显示在桌面壁纸上，你在收纳盒内已分好的虚拟分组会完整保留。")
        }
        .alert("从桌面移除「\(controller.cardDescriptor.title)」卡片？", isPresented: $isConfirmRemoveCardPresented) {
            Button("取消", role: .cancel) {}
            Button("移除卡片", role: .destructive) {
                dismiss()
                controller.coordinator?.removeCard(id: controller.cardDescriptor.id)
            }
        } message: {
            Text("这只会关闭并移除桌面的这张卡片，原目录「\(controller.cardDescriptor.abbreviatedPath)」内的任何文件都不会被修改或删除。")
        }
    }

    private func applyAppearanceChanges() {
        var updated = controller.cardDescriptor
        let trimmed = editedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            updated.title = trimmed
        }
        updated.accentTheme = editedTheme
        updated.iconName = editedIcon
        if updated != controller.cardDescriptor {
            controller.coordinator?.updateCardDescriptor(updated)
        }
    }

    private func refreshLaunchAtLoginStatus() {
        isLaunchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    private func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
            launchAtLoginHint = nil
        } catch {
            refreshLaunchAtLoginStatus()
            launchAtLoginHint = "需要以独立 .app 运行并放入「应用程序」目录才可启用开机自启。"
        }
    }
}

private struct HotKeyRecorderButton: View {
    let hotKey: HotKeyConfig
    @Binding var isRecording: Bool
    let onRecorded: (HotKeyConfig) -> Void

    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(isRecording ? "请按下组合键..." : hotKey.displayString)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isRecording ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isRecording ? Color.accentColor : .clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape 取消录制
                stopRecording()
                return nil
            }
            let modifiers = carbonModifiers(from: event.modifierFlags)
            // 全局快捷键至少包含 Command / Control / Option 之一，防止单键抢占正常输入
            guard (modifiers & UInt32(cmdKey | controlKey | optionKey)) != 0 else {
                NSSound.beep()
                return nil
            }
            let config = HotKeyConfig(keyCode: UInt32(event.keyCode), carbonModifiers: modifiers)
            stopRecording()
            onRecorded(config)
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }
}
