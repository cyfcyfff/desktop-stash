import AppKit
import DesktopStashCore
import SwiftUI

/// 新建桌面自定义路径收纳卡片的独立弹窗控制器
@MainActor
final class CreateCardWindowController: NSObject {
    private weak var coordinator: WorkspaceCoordinator?
    private var window: NSWindow?

    init(coordinator: WorkspaceCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    func showWindowCentered() {
        guard let coordinator else { return }

        if window == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 470, height: 420),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = "新建桌面收纳卡片"
            win.isReleasedWhenClosed = false
            win.level = .floating
            self.window = win
        }

        guard let win = window else { return }
        let rootView = CreateCardView(
            onCreate: { [weak self] url, title, theme, icon in
                coordinator.createDirectoryCard(
                    directoryURL: url,
                    title: title,
                    accentTheme: theme,
                    iconName: icon
                )
                self?.window?.orderOut(nil)
            },
            onCancel: { [weak self] in
                self?.window?.orderOut(nil)
            }
        )
        win.contentViewController = NSHostingController(rootView: rootView)
        win.center()
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
}

private struct CreateCardView: View {
    let onCreate: (URL, String, CardAccentTheme, String) -> Void
    let onCancel: () -> Void

    @State private var selectedURL: URL? = nil
    @State private var cardTitle: String = ""
    @State private var selectedTheme: CardAccentTheme = .indigo
    @State private var selectedIcon: String = "folder.fill"

    private let iconOptions = [
        "folder.fill",
        "arrow.down.circle.fill",
        "doc.text.fill",
        "terminal.fill",
        "tray.full.fill",
        "star.fill",
        "bookmark.fill",
        "flask.fill"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("选择需要放到桌面的自定义路径")
                    .font(.system(size: 14, weight: .semibold))
                Text("卡片将在桌面实时展示该文件夹内全部内容，绝不移动文件或修改隐藏属性。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            // 常用快捷目录 + 文件夹选择器
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    quickPickButton("下载", url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true), icon: "arrow.down.circle.fill")
                    quickPickButton("文稿", url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true), icon: "doc.text.fill")
                    quickPickButton("图片", url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true), icon: "photo.fill")

                    Spacer()

                    Button("选择文件夹...") {
                        pickDirectory()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text(selectedURL?.path ?? "尚未选择文件夹")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(selectedURL == nil ? .tertiary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }

            // 卡片名称
            VStack(alignment: .leading, spacing: 6) {
                Text("卡片名称")
                    .font(.system(size: 12, weight: .medium))
                TextField("例如：下载中心、科研资料、代码仓库", text: $cardTitle)
                    .textFieldStyle(.roundedBorder)
            }

            // 主题色与图标选择
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("主题色")
                        .font(.system(size: 12, weight: .medium))
                    HStack(spacing: 8) {
                        ForEach(CardAccentTheme.allCases, id: \.self) { theme in
                            Circle()
                                .fill(theme.swiftUIColor)
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: selectedTheme == theme ? 2.5 : 0)
                                )
                                .shadow(color: selectedTheme == theme ? theme.swiftUIColor.opacity(0.6) : .clear, radius: 3)
                                .onTapGesture {
                                    selectedTheme = theme
                                }
                        }
                    }
                }

                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("卡片图标")
                    .font(.system(size: 12, weight: .medium))
                HStack(spacing: 8) {
                    ForEach(iconOptions, id: \.self) { icon in
                        let active = selectedIcon == icon
                        Button {
                            selectedIcon = icon
                        } label: {
                            Image(systemName: icon)
                                .font(.system(size: 13))
                                .foregroundStyle(active ? .white : .secondary)
                                .frame(width: 30, height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(active ? selectedTheme.swiftUIColor : Color.primary.opacity(0.07))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer(minLength: 4)

            HStack {
                Button("取消") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("创建并放到桌面") {
                    guard let selectedURL else { return }
                    onCreate(selectedURL, cardTitle, selectedTheme, selectedIcon)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedURL == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 470, height: 420)
    }

    private func quickPickButton(_ label: String, url: URL, icon: String) -> some View {
        Button {
            applySelectedURL(url, suggestedIcon: icon)
        } label: {
            Label(label, systemImage: icon)
                .font(.system(size: 11.5))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func pickDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "选择为收纳卡路径"
        panel.message = "选择一个文件夹，作为新的桌面收纳卡片"
        if panel.runModal() == .OK, let url = panel.url {
            applySelectedURL(url, suggestedIcon: nil)
        }
    }

    private func applySelectedURL(_ url: URL, suggestedIcon: String?) {
        selectedURL = url
        if cardTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPreviousAutoTitle {
            cardTitle = url.lastPathComponent
        }
        if let suggestedIcon {
            selectedIcon = suggestedIcon
        }
    }

    private var isPreviousAutoTitle: Bool {
        guard let prev = selectedURL?.lastPathComponent else { return true }
        return cardTitle == prev || cardTitle == "下载" || cardTitle == "文稿" || cardTitle == "图片"
    }
}
