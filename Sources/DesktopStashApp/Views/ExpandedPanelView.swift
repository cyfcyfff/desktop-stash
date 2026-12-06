import DesktopStashCore
import SwiftUI

/// 展开态毛玻璃主面板：虚拟分组 Tabs、子目录面包屑、即时搜索与底栏原路径提示
struct ExpandedPanelView: View {
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController

    @State private var isDropTargeted = false
    @State private var hoveredDropGroupID: UUID? = nil
    @State private var isCreateGroupPresented = false
    @State private var newGroupName = ""
    @State private var renamingGroup: StashGroup? = nil
    @State private var renameGroupText = ""
    @State private var isCreateFolderPresented = false
    @State private var newFolderName = ""
    @State private var isCreateFilePresented = false
    @State private var newFileName = ""

    var body: some View {
        GeometryReader { proxy in
            let panelWidth = proxy.size.width

            ZStack {
                VisualEffectBackground(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    cornerRadius: 18
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(spacing: 0) {
                    headerBar(panelWidth: panelWidth)
                    SubtleHairlineDivider()
                    searchAndControlBar(panelWidth: panelWidth)
                    navigationStrip
                    SubtleHairlineDivider()

                    ItemCollectionView(
                        store: store,
                        controller: controller,
                        onCreateFolder: {
                            newFolderName = ""
                            isCreateFolderPresented = true
                        },
                        onCreateFile: {
                            newFileName = "未命名.txt"
                            isCreateFilePresented = true
                        }
                    )
                        .overlay(dropOverlayBanner, alignment: .bottom)

                    SubtleHairlineDivider()
                    footerPathBar(panelWidth: panelWidth)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isDropTargeted
                            ? controller.cardDescriptor.accentTheme.swiftUIColor.opacity(0.9)
                            : Color.white.opacity(0.24),
                        lineWidth: isDropTargeted ? 2 : 1
                    )
                    .allowsHitTesting(false)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .frame(
            minWidth: DesktopWindowController.minExpandedSize.width,
            maxWidth: .infinity,
            minHeight: DesktopWindowController.minExpandedSize.height,
            maxHeight: .infinity
        )
        .overlay {
            WindowEdgeResizeOverlay(minSize: DesktopWindowController.minExpandedSize) { newSize in
                controller.persistExpandedResize(size: newSize)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            ResizeCornerGripView()
                .padding(7)
                .allowsHitTesting(false)
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            FileDropExtractor.extractFileURLs(from: providers) { urls in
                guard !urls.isEmpty else { return }
                let targetGroup = store.isInSubdirectory ? nil : store.selectedGroupID
                store.stash(urls: urls, intoGroup: targetGroup)
            }
            return true
        }
        .alert("新建虚拟分组", isPresented: $isCreateGroupPresented) {
            TextField("例如：课程资料、临时下载", text: $newGroupName)
            Button("取消", role: .cancel) {
                newGroupName = ""
            }
            Button("创建") {
                if let created = store.createGroup(name: newGroupName) {
                    store.selectedGroupID = created.id
                }
                newGroupName = ""
            }
        } message: {
            Text("分组仅用于面板内整理归类，绝不会移动或修改桌面上的真实文件路径。")
        }
        .alert(
            "重命名分组",
            isPresented: Binding(
                get: { renamingGroup != nil },
                set: { if !$0 { renamingGroup = nil } }
            )
        ) {
            TextField("分组名称", text: $renameGroupText)
            Button("取消", role: .cancel) {
                renamingGroup = nil
            }
            Button("保存") {
                if let target = renamingGroup {
                    store.renameGroup(id: target.id, newName: renameGroupText)
                }
                renamingGroup = nil
            }
        }
        .alert("新建文件夹", isPresented: $isCreateFolderPresented) {
            TextField("例如：项目资料、论文草稿", text: $newFolderName)
            Button("取消", role: .cancel) {
                newFolderName = ""
            }
            Button("创建") {
                let targetGroup = store.isInSubdirectory ? nil : store.selectedGroupID
                store.createNewFolder(named: newFolderName, inGroup: targetGroup)
                newFolderName = ""
            }
        } message: {
            Text("将在「\(store.currentBrowsedDirectoryURL.lastPathComponent)」中创建真实文件夹，并自动归入当前分类。")
        }
        .alert("新建文件", isPresented: $isCreateFilePresented) {
            TextField("例如：笔记.md、待办.txt", text: $newFileName)
            Button("取消", role: .cancel) {
                newFileName = ""
            }
            Button("创建") {
                let targetGroup = store.isInSubdirectory ? nil : store.selectedGroupID
                store.createNewFile(named: newFileName, inGroup: targetGroup)
                newFileName = ""
            }
        } message: {
            Text("将在「\(store.currentBrowsedDirectoryURL.lastPathComponent)」中创建真实文件，并自动归入当前分类。")
        }
    }

    // MARK: - 顶部标题栏（空白区域支持拖动整个面板）

    private func headerBar(panelWidth: CGFloat) -> some View {
        ZStack {
            WindowDragClickArea(
                onTap: nil,
                onDragEnded: {
                    controller.persistCurrentDragOrigin()
                }
            )

            HStack(spacing: panelWidth < 380 ? 5 : 8) {
                let accent = controller.cardDescriptor.accentTheme.swiftUIColor
                Image(systemName: controller.cardDescriptor.iconName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(accent)

                Text(controller.cardDescriptor.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if panelWidth >= 500 {
                    Text(store.cardMode == .desktopCurated ? "已收纳 \(store.items.count) 项" : "共 \(store.items.count) 项")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .fixedSize(horizontal: true, vertical: false)

                    if store.isTemporaryReveal {
                        Text("临时显隐中")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.16)))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                } else if panelWidth >= 380 {
                    Text("\(store.items.count)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 2)

                HStack(spacing: panelWidth < 380 ? 4 : 6) {
                    HeaderIconButton(
                        systemName: "plus.rectangle.on.folder",
                        isActive: false,
                        helpText: "新建自定义路径桌面卡片..."
                    ) {
                        controller.coordinator?.openCreateCardWindow()
                    }

                    if store.cardMode == .desktopCurated {
                        HeaderIconButton(
                            systemName: store.isTemporaryReveal ? "eye.slash.fill" : "eye",
                            isActive: store.isTemporaryReveal,
                            activeColor: .orange,
                            helpText: store.isTemporaryReveal ? "隐藏桌面壁纸原生图标（访达内始终可见）" : "临时在桌面壁纸显示原生图标"
                        ) {
                            store.setTemporaryReveal(!store.isTemporaryReveal)
                        }

                        if panelWidth >= 520 {
                            Button {
                                controller.isBatchOrganizePresented = true
                            } label: {
                                Label("批量分组", systemImage: "checklist")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .help("扫描 ~/Desktop 批量将项目归类到虚拟分组")
                        } else {
                            HeaderIconButton(
                                systemName: "checklist",
                                isActive: false,
                                helpText: "批量分组（整理 ~/Desktop 到虚拟分组）"
                            ) {
                                controller.isBatchOrganizePresented = true
                            }
                        }
                    } else {
                        HeaderIconButton(
                            systemName: "arrow.clockwise",
                            isActive: false,
                            helpText: "立即同步此目录内容"
                        ) {
                            store.reconcileWithDisk()
                            store.showToast("已刷新「\(controller.cardDescriptor.title)」")
                        }

                        HeaderIconButton(
                            systemName: "macwindow",
                            isActive: false,
                            helpText: "在访达中打开原文件夹"
                        ) {
                            controller.openInFinder(controller.cardDescriptor.directoryURL)
                        }
                    }

                    HeaderIconButton(
                        systemName: "arrow.triangle.2.circlepath",
                        isActive: false,
                        helpText: "翻转查看背面名片 (⌘B)"
                    ) {
                        store.toggleFlipSide()
                    }

                    HeaderIconButton(
                        systemName: "gearshape",
                        isActive: false,
                        helpText: "卡片设置与外观"
                    ) {
                        controller.isSettingsPresented = true
                    }

                    HeaderIconButton(
                        systemName: store.isPinned ? "pin.fill" : "pin",
                        isActive: store.isPinned,
                        activeColor: accent,
                        helpText: store.isPinned ? "取消常驻展开（失焦自动收起）" : "钉住面板（常驻展开）"
                    ) {
                        store.isPinned.toggle()
                        store.showToast(store.isPinned ? "已锁定常驻展开" : "已取消锁定，失焦将自动收起")
                    }

                    HeaderIconButton(
                        systemName: "chevron.up",
                        isActive: false,
                        helpText: "收起为桌面小卡片"
                    ) {
                        controller.collapse()
                    }
                }
            }
            .padding(.horizontal, panelWidth < 380 ? 11 : 14)
        }
        .frame(height: 44)
    }

    // MARK: - 搜索与排序栏

    private func searchAndControlBar(panelWidth: CGFloat) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                TextField(panelWidth < 400 ? "搜索名称/拼音..." : "搜索文件名或拼音首字母...", text: $store.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(minWidth: 50, maxWidth: .infinity)

                if !store.searchText.isEmpty {
                    Button {
                        store.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )

            Menu {
                ForEach(ItemSortOrder.allCases, id: \.self) { order in
                    Button {
                        store.sortOrder = order
                    } label: {
                        if store.sortOrder == order {
                            Label(order.title, systemImage: "checkmark")
                        } else {
                            Text(order.title)
                        }
                    }
                }
            } label: {
                if panelWidth >= 430 {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(store.sortOrder.title)
                    }
                    .font(.system(size: 11.5))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
                } else {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 11.5))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("排序方式：\(store.sortOrder.title)")

            Menu {
                Button {
                    newFolderName = ""
                    isCreateFolderPresented = true
                } label: {
                    Label("新建文件夹...", systemImage: "folder.badge.plus")
                }

                Button {
                    newFileName = "未命名.txt"
                    isCreateFilePresented = true
                } label: {
                    Label("新建文件...", systemImage: "doc.badge.plus")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("新建文件或文件夹")

            ViewModeTogglePill(viewMode: $store.viewMode)
        }
        .padding(.horizontal, panelWidth < 380 ? 11 : 14)
        .padding(.vertical, 8)
    }

    // MARK: - 虚拟分组标签栏（支持鼠标滚轮横向滚动查看后续分类）

    private var navigationStrip: some View {
        groupTabsBar
    }

    private var groupTabsBar: some View {
        let accent = controller.cardDescriptor.accentTheme.swiftUIColor
        return ScrollViewReader { scrollProxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    GroupTabPill(
                        title: "全部",
                        iconName: "square.stack.3d.up.fill",
                        count: store.itemCount(for: nil),
                        isSelected: store.selectedGroupID == nil,
                        isDropHover: false,
                        accentColor: accent
                    ) {
                        store.selectedGroupID = nil
                        withAnimation(.easeOut(duration: 0.2)) {
                            scrollProxy.scrollTo("all", anchor: .center)
                        }
                    }
                    .id("all")

                    ForEach(store.groups) { group in
                        GroupTabPill(
                            title: group.name,
                            iconName: group.iconName,
                            count: store.itemCount(for: group.id),
                            isSelected: store.selectedGroupID == group.id,
                            isDropHover: hoveredDropGroupID == group.id,
                            accentColor: accent
                        ) {
                            store.selectedGroupID = group.id
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo(group.id.uuidString, anchor: .center)
                            }
                        }
                        .id(group.id.uuidString)
                        .onDrop(
                            of: [.fileURL],
                            isTargeted: Binding(
                                get: { hoveredDropGroupID == group.id },
                                set: { hoveredDropGroupID = $0 ? group.id : (hoveredDropGroupID == group.id ? nil : hoveredDropGroupID) }
                            )
                        ) { providers in
                            FileDropExtractor.extractFileURLs(from: providers) { urls in
                                guard !urls.isEmpty else { return }
                                store.stash(urls: urls, intoGroup: group.id)
                            }
                            return true
                        }
                        .contextMenu {
                            Button("重命名分组") {
                                renameGroupText = group.name
                                renamingGroup = group
                            }
                            if store.cardMode == .directoryMirror || store.groups.count > 1 {
                                Button("删除分组", role: .destructive) {
                                    store.deleteGroup(id: group.id)
                                }
                            }
                        }
                    }

                    Button {
                        newGroupName = ""
                        isCreateGroupPresented = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.primary.opacity(0.07)))
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .help("新建虚拟分组")
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 9)
                .background(HorizontalWheelScrollBridge())
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.02),
                        .init(color: .black, location: 0.98),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
    }

    // MARK: - 拖放指示与底栏真实路径展示

    @ViewBuilder
    private var dropOverlayBanner: some View {
        if isDropTargeted && hoveredDropGroupID == nil {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                Text("松手收纳到此处（原路径始终保留在 ~/Desktop）")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.accentColor.opacity(0.92)))
            .padding(.bottom, 10)
            .shadow(radius: 6)
        }
    }

    private func footerPathBar(panelWidth: CGFloat) -> some View {
        let activeURL = activeFooterURL
        return HStack(spacing: 6) {
            Image(systemName: "link")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            Text(panelWidth < 400 ? activeURL.path : "真实路径: \(activeURL.path)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Button {
                controller.copyPath(activeURL)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("复制完整真实路径")

            if panelWidth >= 460 {
                Text("Space 预览 · \(store.hotKey.displayString) 呼出")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.leading, 4)
            }
        }
        .padding(.leading, panelWidth < 380 ? 11 : 14)
        .padding(.trailing, 24)
        .frame(height: 30)
    }

    private var activeFooterURL: URL {
        if let selectedID = store.selectedBrowserItemID,
           let item = store.browserItems.first(where: { $0.id == selectedID }) {
            return item.url
        }
        return store.currentBrowsedDirectoryURL
    }
}

private struct HeaderIconButton: View {
    let systemName: String
    let isActive: Bool
    var activeColor: Color = .accentColor
    let helpText: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? activeColor : (isHovering ? .primary : .secondary))
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isActive
                                ? activeColor.opacity(0.16)
                                : Color.primary.opacity(isHovering ? 0.11 : 0.06)
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .help(helpText)
    }
}

private struct GroupTabPill: View {
    let title: String
    let iconName: String
    let count: Int
    let isSelected: Bool
    let isDropHover: Bool
    var accentColor: Color = .accentColor
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: iconName)
                    .font(.system(size: 10.5))
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 10, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        isDropHover
                            ? accentColor.opacity(0.8)
                            : (isSelected ? accentColor : Color.primary.opacity(isHovering ? 0.12 : 0.07))
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isDropHover
                            ? Color.white
                            : (isSelected ? Color.clear : Color.primary.opacity(0.08)),
                        lineWidth: isDropHover ? 1.2 : 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

/// 定制圆角毛玻璃风格的网格/列表视图切换开关
private struct ViewModeTogglePill: View {
    @Binding var viewMode: PanelViewMode

    var body: some View {
        HStack(spacing: 2) {
            modeButton(mode: .grid, icon: "square.grid.2x2", helpText: "网格视图")
            modeButton(mode: .list, icon: "list.bullet", helpText: "列表视图")
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private func modeButton(mode: PanelViewMode, icon: String, helpText: String) -> some View {
        let selected = (viewMode == mode)
        return Button {
            withAnimation(.easeOut(duration: 0.15)) {
                viewMode = mode
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? .primary : .secondary)
                .frame(width: 26, height: 21)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color.primary.opacity(0.13) : .clear)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

/// 柔和微透明内缩高光分割线
private struct SubtleHairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.5)
            .padding(.horizontal, 12)
    }
}

/// 右下角半透明斜纹缩放手柄角标（仅作视觉提示，鼠标交互由 WindowEdgeResizeOverlay 接管）
private struct ResizeCornerGripView: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: size.width - 9, y: size.height - 1))
            path.addLine(to: CGPoint(x: size.width - 1, y: size.height - 9))
            path.move(to: CGPoint(x: size.width - 5, y: size.height - 1))
            path.addLine(to: CGPoint(x: size.width - 1, y: size.height - 5))
            context.stroke(
                path,
                with: .color(Color.primary.opacity(0.28)),
                style: StrokeStyle(lineWidth: 1.3, lineCap: .round)
            )
        }
        .frame(width: 12, height: 12)
    }
}
