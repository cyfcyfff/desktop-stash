import AppKit
import DesktopStashCore
import SwiftUI

/// 轻量化系统图标缓存加载器：使用 NSCache 自动响应系统内存回收，并按目标 Retina 尺寸光栅化去除冗余 1024px 图层
@MainActor
enum SystemIconLoader {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        return c
    }()

    static func icon(for url: URL, size: CGFloat = 64) -> NSImage {
        let key = "\(url.path)|\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let rawIcon = NSWorkspace.shared.icon(forFile: url.path)
        let targetSize = NSSize(width: size, height: size)

        // 按 2x Retina 分辨率精确生成单层位图，清晰度 100% 一致且内存占用大幅降低
        let rendered = NSImage(size: targetSize, flipped: false) { rect in
            rawIcon.draw(in: rect, from: .zero, operation: .copy, fraction: 1.0)
            return true
        }
        cache.setObject(rendered, forKey: key)
        return rendered
    }
}

/// 展开面板内容区：支持网格与列表切换、双击钻取/打开、空格预览、拖出到外部软件及完整右键菜单
struct ItemCollectionView: View {
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    var onCreateFolder: (() -> Void)? = nil
    var onCreateFile: (() -> Void)? = nil

    private let gridColumns = [
        GridItem(.adaptive(minimum: 84, maximum: 112), spacing: 10)
    ]

    var body: some View {
        Group {
            if store.browserItems.isEmpty {
                emptyStateView
            } else {
                AutoHidingVerticalScrollView {
                    if store.viewMode == .grid {
                        LazyVGrid(columns: gridColumns, spacing: 14) {
                            ForEach(store.browserItems) { item in
                                GridItemTile(
                                    item: item,
                                    isSelected: store.selectedBrowserItemID == item.id,
                                    store: store,
                                    controller: controller
                                )
                            }
                        }
                        .padding(14)
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(store.browserItems) { item in
                                ListItemRow(
                                    item: item,
                                    isSelected: store.selectedBrowserItemID == item.id,
                                    store: store,
                                    controller: controller
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    store.selectedBrowserItemID = nil
                }
            }
        }
        .contextMenu {
            if let onCreateFolder {
                Button {
                    onCreateFolder()
                } label: {
                    Label("新建文件夹...", systemImage: "folder.badge.plus")
                }
            }
            if let onCreateFile {
                Button {
                    onCreateFile()
                } label: {
                    Label("新建文件...", systemImage: "doc.badge.plus")
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: store.searchText.isEmpty ? "tray" : "magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)

            Text(emptyTitle)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary)

            Text(emptySubtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            if store.items.isEmpty && store.cardMode == .desktopCurated && !store.isInSubdirectory {
                Button {
                    controller.isBatchOrganizePresented = true
                } label: {
                    Label("扫描桌面一键收纳", systemImage: "checklist")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .padding(.top, 4)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyTitle: String {
        if !store.searchText.isEmpty {
            return "没有找到匹配「\(store.searchText)」的项目"
        }
        if store.isInSubdirectory {
            return "此文件夹为空"
        }
        if store.cardMode == .directoryMirror {
            return "该目录下暂无可显示的项目"
        }
        return "还没有收纳的桌面文件"
    }

    private var emptySubtitle: String {
        if !store.searchText.isEmpty {
            return "支持文件名、全拼与拼音首字母搜索"
        }
        if store.cardMode == .directoryMirror {
            return "新增或移入该文件夹的文件会自动出现在此卡片中。"
        }
        return "把桌面上的文件夹/文件直接拖到这里，或点击右上角「整理桌面」批量勾选；真实路径将始终留在 ~/Desktop 不变。"
    }
}

private struct GridItemTile: View {
    let item: BrowserItem
    let isSelected: Bool
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: SystemIconLoader.icon(for: item.url, size: 64))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 58, height: 58)
                    .padding(6)

                if isHovering {
                    Button {
                        controller.openInFinder(item.url)
                    } label: {
                        Image(systemName: "arrow.up.right.circle.fill")
                            .font(.system(size: 15))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, controller.cardDescriptor.accentTheme.swiftUIColor)
                    }
                    .buttonStyle(.plain)
                    .help("在访达中打开")
                    .offset(x: 4, y: -2)
                }
            }

            Text(item.name)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(height: 30, alignment: .top)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(tileBackgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.65) : .clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .onTapGesture(count: 2) {
            store.selectedBrowserItemID = item.id
            controller.openBrowserItem(item)
        }
        .onTapGesture(count: 1) {
            store.selectedBrowserItemID = item.id
            QuickLookCoordinator.shared.updateSelectionIfVisible(item.url)
        }
        .onDrag {
            let provider = NSItemProvider(object: item.url as NSURL)
            provider.suggestedName = item.name
            return provider
        }
        .contextMenu {
            ItemContextMenu(item: item, store: store, controller: controller)
        }
    }

    private var tileBackgroundColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.18)
        }
        if isHovering {
            return Color.primary.opacity(0.08)
        }
        return .clear
    }
}

private struct ListItemRow: View {
    let item: BrowserItem
    let isSelected: Bool
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: SystemIconLoader.icon(for: item.url, size: 28))
                .resizable()
                .interpolation(.high)
                .frame(width: 24, height: 24)

            Text(item.name)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            if let groupID = item.groupID,
               store.selectedGroupID == nil,
               let group = store.groups.first(where: { $0.id == groupID }) {
                Text(group.name)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }

            if isHovering {
                HStack(spacing: 6) {
                    Button {
                        controller.openInFinder(item.url)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.plain)
                    .help("在访达中打开")
                }
                .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 5) {
                    Text(Self.dateFormatter.string(from: item.modifiedAt))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()

                    if FileVisibilityService.isBrowsableDirectory(item.url) {
                        Image(systemName: "arrow.up.forward")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : (isHovering ? Color.primary.opacity(0.06) : .clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .onTapGesture(count: 2) {
            store.selectedBrowserItemID = item.id
            controller.openBrowserItem(item)
        }
        .onTapGesture(count: 1) {
            store.selectedBrowserItemID = item.id
            QuickLookCoordinator.shared.updateSelectionIfVisible(item.url)
        }
        .onDrag {
            let provider = NSItemProvider(object: item.url as NSURL)
            provider.suggestedName = item.name
            return provider
        }
        .contextMenu {
            ItemContextMenu(item: item, store: store, controller: controller)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df
    }()
}

private struct ItemContextMenu: View {
    let item: BrowserItem
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController

    var body: some View {
        let isFolder = FileVisibilityService.isBrowsableDirectory(item.url)

        if isFolder {
            Button {
                controller.openInFinder(item.url)
            } label: {
                Label("在访达中打开", systemImage: "macwindow")
            }
        } else {
            Button {
                controller.openBrowserItem(item)
            } label: {
                Label("打开文件", systemImage: "doc.viewfinder")
            }

            Button {
                controller.openInFinder(item.url)
            } label: {
                Label("在访达中显示", systemImage: "macwindow")
            }
        }

        Button {
            QuickLookCoordinator.shared.togglePreview(for: item.url)
        } label: {
            Label("快速查看 (Space)", systemImage: "eye")
        }

        Divider()

        Button {
            controller.openInTerminal(item.url)
        } label: {
            Label("在终端中打开", systemImage: "terminal")
        }

        Button {
            controller.copyPath(item.url)
        } label: {
            Label("复制真实路径", systemImage: "doc.on.doc")
        }

        if let stashedID = item.stashedItemID {
            Divider()

            Menu {
                ForEach(store.groups) { group in
                    Button {
                        store.moveItem(itemID: stashedID, toGroup: group.id)
                    } label: {
                        if item.groupID == group.id {
                            Label(group.name, systemImage: "checkmark")
                        } else {
                            Text(group.name)
                        }
                    }
                }
            } label: {
                Label("移动到分组", systemImage: "folder.badge.gearshape")
            }

            if store.cardMode == .desktopCurated && item.groupID != StashGroup.defaultUnsortedID {
                Button {
                    store.moveItem(itemID: stashedID, toGroup: StashGroup.defaultUnsortedID)
                } label: {
                    Label("移至待整理", systemImage: "tray.and.arrow.up")
                }
            } else if store.cardMode == .directoryMirror && item.groupID != nil {
                Button {
                    store.moveItem(itemID: stashedID, toGroup: nil)
                } label: {
                    Label("移出当前分组", systemImage: "tray.and.arrow.up")
                }
            }
        }

        Divider()

        Button(role: .destructive) {
            QuickLookCoordinator.shared.closeIfVisible()
            store.trashItem(at: item.url)
        } label: {
            Label("移到废纸篓", systemImage: "trash")
        }
    }
}
