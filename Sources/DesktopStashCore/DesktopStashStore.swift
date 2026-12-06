import Foundation

/// 桌面收纳核心状态仓库（所有文件系统显隐与分组元数据都在此集中调度）
@MainActor
public final class DesktopStashStore: ObservableObject {
    @Published public private(set) var groups: [StashGroup]
    @Published public private(set) var items: [StashedItem]
    @Published public private(set) var whitelistedNames: Set<String>
    @Published public private(set) var isTemporaryReveal: Bool
    @Published public var isPinned: Bool {
        didSet { saveState() }
    }
    @Published public var autoStashFolders: Bool {
        didSet {
            saveState()
            if autoStashFolders {
                reconcileWithDisk()
            }
        }
    }
    @Published public var autoStashFiles: Bool {
        didSet {
            saveState()
            if autoStashFiles {
                reconcileWithDisk()
            }
        }
    }
    @Published public var sortOrder: ItemSortOrder {
        didSet {
            saveState()
            refreshBrowserItems()
        }
    }
    @Published public var viewMode: PanelViewMode {
        didSet { saveState() }
    }
    @Published public private(set) var hotKey: HotKeyConfig
    @Published public var collapsedOrigin: CodablePoint? {
        didSet { saveState() }
    }
    @Published public var expandedSize: CodableSize? {
        didSet { saveState() }
    }
    @Published public var isFlippedToBack: Bool {
        didSet { saveState() }
    }
    @Published public var backCardProfile: BackCardProfile {
        didSet { saveState() }
    }

    // 界面浏览与交互状态（不持久化）
    @Published public var selectedGroupID: UUID? = nil {
        didSet {
            if !navigationStack.isEmpty {
                navigationStack = []
            }
            refreshBrowserItems()
        }
    }
    @Published public var searchText: String = "" {
        didSet { refreshBrowserItems() }
    }
    @Published public private(set) var navigationStack: [URL] = []
    @Published public private(set) var browserItems: [BrowserItem] = []
    @Published public var selectedBrowserItemID: String? = nil
    @Published public private(set) var toastMessage: String? = nil

    public let desktopURL: URL
    public let stateFileURL: URL
    public let cardMode: StashCardMode
    public let assetManager: BackCardAssetManager
    private let manageSystemDesktopIcons: Bool

    private let searchMatcher = SearchMatcher()
    private var watcher: DesktopDirectoryWatcher?
    private var isInternalReconciling = false
    private var toastDismissWorkItem: DispatchWorkItem?

    public init(
        desktopURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true),
        stateFileURL: URL = DesktopStashStore.defaultStateFileURL(),
        cardMode: StashCardMode = .desktopCurated,
        manageSystemDesktopIcons: Bool = false,
        enableWatcher: Bool = true
    ) {
        self.desktopURL = desktopURL.resolvingSymlinksInPath().standardizedFileURL
        self.stateFileURL = stateFileURL.standardizedFileURL
        self.cardMode = cardMode
        self.assetManager = BackCardAssetManager(baseDirectoryURL: self.stateFileURL.deletingLastPathComponent())
        self.manageSystemDesktopIcons = (cardMode == .desktopCurated) ? manageSystemDesktopIcons : false

        let stateExistsOnDisk = FileManager.default.fileExists(atPath: self.stateFileURL.path)
        let loaded = Self.loadState(from: self.stateFileURL)
        if !stateExistsOnDisk && cardMode == .directoryMirror {
            self.groups = StashGroup.defaultMirrorGroups()
        } else {
            self.groups = loaded.groups.isEmpty ? StashGroup.defaultGroups() : loaded.groups
        }
        self.items = loaded.items
        self.whitelistedNames = Set(loaded.whitelistedNames)
        self.isTemporaryReveal = cardMode == .desktopCurated ? loaded.isTemporaryReveal : false
        self.isPinned = loaded.isPinned
        self.autoStashFolders = cardMode == .desktopCurated ? loaded.autoStashFolders : false
        self.autoStashFiles = cardMode == .desktopCurated ? loaded.autoStashFiles : false
        self.sortOrder = loaded.sortOrder
        self.viewMode = loaded.viewMode
        self.hotKey = loaded.hotKey
        self.collapsedOrigin = loaded.collapsedOrigin
        self.expandedSize = loaded.expandedSize
        self.isFlippedToBack = loaded.isFlippedToBack ?? false
        let fallbackTitle = cardMode == .desktopCurated ? "我的桌面空间" : self.desktopURL.lastPathComponent
        self.backCardProfile = loaded.backCardProfile ?? BackCardProfile.defaultProfile(forTitle: fallbackTitle)

        // 首次启动创建默认状态文件，确保后续设置可见
        if !stateExistsOnDisk {
            saveState()
        }

        // 启动时清除旧版 UF_HIDDEN 残留，确保访达桌面 100% 原样可见
        if cardMode == .desktopCurated {
            unhideLegacyHiddenItemsOnDesktop()
            if self.manageSystemDesktopIcons {
                DesktopIconVisibilityService.setDesktopIconsHidden(!self.isTemporaryReveal)
            }
        }

        // 同步目录内容并保留用户虚拟分组
        reconcileWithDisk()

        if enableWatcher {
            let dirWatcher = DesktopDirectoryWatcher(directoryURL: self.desktopURL) { [weak self] in
                self?.reconcileWithDisk()
            }
            dirWatcher.start()
            self.watcher = dirWatcher
        }
    }

    public nonisolated static func defaultStateFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("DesktopStash", isDirectory: true)
            .appendingPathComponent("state.json", isDirectory: false)
    }

    // MARK: - 收纳与移回桌面核心逻辑

    @discardableResult
    public func stash(urls: [URL], intoGroup targetGroupID: UUID? = nil) -> StashOperationResult {
        var result = StashOperationResult()
        var didMutate = false
        let resolvedGroupID = targetGroupID ?? selectedGroupID ?? defaultGroupIDForNewStash()

        isInternalReconciling = true
        defer {
            isInternalReconciling = false
            if didMutate {
                saveState()
            }
            refreshBrowserItems()
        }

        for rawURL in urls {
            switch FileVisibilityService.validateDesktopItem(rawURL, desktopURL: desktopURL) {
            case .failure(let error):
                switch error {
                case .notInDesktopRoot:
                    result.rejectedNonDesktopCount += 1
                case .fileDoesNotExist, .systemOrTransientItem:
                    result.ignoredSystemOrMissingCount += 1
                }
            case .success(let validURL):
                let fileName = validURL.lastPathComponent
                let isDir = FileVisibilityService.isAnyDirectory(validURL)

                // 用户显式手动收纳某文件时，移除免自动收纳白名单记录
                if whitelistedNames.remove(fileName) != nil {
                    didMutate = true
                }

                if let existingIndex = items.firstIndex(where: { $0.fileName == fileName }) {
                    // 已存在记录：若传入了目标分组则更新虚拟分组，绝不隐藏原文件
                    if let targetGroupID, items[existingIndex].groupID != targetGroupID {
                        items[existingIndex].groupID = targetGroupID
                        didMutate = true
                        result.updatedGroupCount += 1
                    }
                } else {
                    let newItem = StashedItem(
                        fileName: fileName,
                        groupID: cardMode == .directoryMirror ? targetGroupID : resolvedGroupID,
                        stashedAt: Date(),
                        isDirectory: isDir
                    )
                    items.append(newItem)
                    didMutate = true
                    result.newlyStashedCount += 1
                }
            }
        }

        presentOperationToast(for: result)
        return result
    }

    /// 兼容旧调用：将项目移出当前分组并归入「待整理」（原文件始终在访达可见）
    public func unstash(itemID: UUID, showFeedback: Bool = true) {
        guard cardMode == .desktopCurated else { return }
        guard let index = items.firstIndex(where: { $0.id == itemID }) else {
            return
        }
        let item = items[index]
        let fileURL = item.resolvedURL(in: desktopURL)
        if FileManager.default.fileExists(atPath: fileURL.path), FileVisibilityService.isFileHidden(fileURL) {
            try? FileVisibilityService.setFileHidden(false, at: fileURL)
        }

        let fallbackGroupID = defaultGroupIDForNewStash()
        if items[index].groupID != fallbackGroupID {
            items[index].groupID = fallbackGroupID
            saveState()
            refreshBrowserItems()
        }

        if showFeedback {
            showToast("已将「\(item.fileName)」移至待整理")
        }
    }

    public func unstash(fileNames: [String]) {
        guard cardMode == .desktopCurated else { return }
        let nameSet = Set(fileNames)
        let matchingIDs = items.filter { nameSet.contains($0.fileName) }.map(\.id)
        guard !matchingIDs.isEmpty else { return }

        for id in matchingIDs {
            unstash(itemID: id, showFeedback: false)
        }
        showToast("已将 \(matchingIDs.count) 项移至待整理")
    }

    /// 切换桌面壁纸层原生图标显隐（访达文件夹内部永远保持原样完整可见）
    public func setTemporaryReveal(_ reveal: Bool) {
        guard cardMode == .desktopCurated else { return }
        guard isTemporaryReveal != reveal else { return }
        isTemporaryReveal = reveal

        saveState()
        if manageSystemDesktopIcons {
            DesktopIconVisibilityService.setDesktopIconsHidden(!reveal)
        }

        showToast(reveal ? "已在桌面壁纸显示原生图标" : "已隐藏桌面壁纸图标（访达内保持完整可见）")
    }

    /// 恢复桌面壁纸原生图标可见（不丢弃已有虚拟分组记录）
    public func restoreAllToDesktop() {
        guard cardMode == .desktopCurated else { return }
        unhideLegacyHiddenItemsOnDesktop()
        isTemporaryReveal = true
        saveState()
        if manageSystemDesktopIcons {
            DesktopIconVisibilityService.setDesktopIconsHidden(false)
        }
        showToast("已恢复桌面壁纸原生图标显示（访达与收纳分组均完整保留）")
    }

    /// 退出应用时恢复壁纸原生图标可见（保留下次启动自动隐藏壁纸的配置）
    public func restoreDesktopIconsForQuit() {
        guard cardMode == .desktopCurated else { return }
        unhideLegacyHiddenItemsOnDesktop()
        if manageSystemDesktopIcons {
            DesktopIconVisibilityService.setDesktopIconsHidden(false)
        }
    }

    // MARK: - 虚拟分组 CRUD 与白名单管理

    @discardableResult
    public func createGroup(name: String, iconName: String = "folder.fill") -> StashGroup? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let nextOrder = (groups.map(\.sortOrder).max() ?? -1) + 1
        let group = StashGroup(name: trimmed, iconName: iconName, sortOrder: nextOrder)
        groups.append(group)
        saveState()
        return group
    }

    public func renameGroup(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = groups.firstIndex(where: { $0.id == id }) else {
            return
        }
        groups[idx].name = trimmed
        saveState()
    }

    public func deleteGroup(id: UUID) {
        guard (cardMode == .directoryMirror || groups.count > 1),
              let idx = groups.firstIndex(where: { $0.id == id }) else {
            return
        }
        let removed = groups.remove(at: idx)
        let fallbackGroupID: UUID? = cardMode == .directoryMirror
            ? nil
            : (groups.first(where: { $0.id == StashGroup.defaultUnsortedID })?.id ?? groups.first?.id)

        for i in items.indices where items[i].groupID == removed.id {
            items[i].groupID = fallbackGroupID
        }
        if selectedGroupID == removed.id {
            selectedGroupID = nil
        }
        saveState()
        refreshBrowserItems()
        showToast("已删除分组「\(removed.name)」，原文件已保留在「全部」")
    }

    public func moveItem(itemID: UUID, toGroup groupID: UUID?) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        items[idx].groupID = groupID
        saveState()
        refreshBrowserItems()
        if let groupID, let group = groups.first(where: { $0.id == groupID }) {
            showToast("已归类到「\(group.name)」")
        } else if groupID == nil && cardMode == .directoryMirror {
            showToast("已从当前分组移出，仍可在「全部」中查看")
        }
    }

    public func toggleWhitelist(fileName: String) {
        if whitelistedNames.contains(fileName) {
            whitelistedNames.remove(fileName)
        } else {
            whitelistedNames.insert(fileName)
        }
        saveState()
    }

    public func updateHotKey(_ newHotKey: HotKeyConfig) {
        hotKey = newHotKey
        saveState()
    }

    // MARK: - 面板内新建文件 / 文件夹与安全移到废纸篓

    /// 校验新建名称合法性（禁止路径分隔符及空白）
    private static func sanitizeNewEntryName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains(":") else {
            return nil
        }
        return trimmed
    }

    /// 在当前目录创建新文件夹，并在顶层时自动归入指定虚拟分组
    @discardableResult
    public func createNewFolder(named rawName: String, inGroup targetGroupID: UUID? = nil) -> URL? {
        guard let name = Self.sanitizeNewEntryName(rawName) else {
            showToast("名称不能为空，且不能包含 / 或 :")
            return nil
        }

        let dir = currentBrowsedDirectoryURL
        let destination = dir.appendingPathComponent(name, isDirectory: true)
        let fm = FileManager.default

        if fm.fileExists(atPath: destination.path) {
            showToast("「\(name)」已存在，请换一个名称")
            return nil
        }

        do {
            try fm.createDirectory(at: destination, withIntermediateDirectories: false)
            registerNewlyCreatedEntryIfTopLevel(
                fileName: name,
                isDirectory: true,
                targetGroupID: targetGroupID
            )
            selectedBrowserItemID = destination.standardizedFileURL.path
            showToast("已新建文件夹「\(name)」")
            return destination
        } catch {
            showToast("新建文件夹失败：\(error.localizedDescription)")
            return nil
        }
    }

    /// 在当前目录创建新文件，并在顶层时自动归入指定虚拟分组
    @discardableResult
    public func createNewFile(named rawName: String, inGroup targetGroupID: UUID? = nil) -> URL? {
        guard let name = Self.sanitizeNewEntryName(rawName) else {
            showToast("文件名不能为空，且不能包含 / 或 :")
            return nil
        }

        let dir = currentBrowsedDirectoryURL
        let destination = dir.appendingPathComponent(name, isDirectory: false)
        let fm = FileManager.default

        if fm.fileExists(atPath: destination.path) {
            showToast("「\(name)」已存在，请换一个名称")
            return nil
        }

        guard fm.createFile(atPath: destination.path, contents: Data()) else {
            showToast("新建文件失败，请检查目录写入权限")
            return nil
        }

        registerNewlyCreatedEntryIfTopLevel(
            fileName: name,
            isDirectory: false,
            targetGroupID: targetGroupID
        )
        selectedBrowserItemID = destination.standardizedFileURL.path
        showToast("已新建文件「\(name)」")
        return destination
    }

    /// 将文件或文件夹安全移至系统废纸篓（可在废纸篓放回原处）
    @discardableResult
    public func trashItem(at url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        let name = standardized.lastPathComponent
        let fm = FileManager.default

        guard fm.fileExists(atPath: standardized.path) else {
            reconcileWithDisk()
            return false
        }

        do {
            var trashedURL: NSURL?
            try fm.trashItem(at: standardized, resultingItemURL: &trashedURL)
            items.removeAll { $0.resolvedURL(in: desktopURL).standardizedFileURL == standardized }
            if selectedBrowserItemID == standardized.path {
                selectedBrowserItemID = nil
            }
            saveState()
            refreshBrowserItems()
            showToast("已将「\(name)」移到废纸篓")
            return true
        } catch {
            showToast("移到废纸篓失败：\(error.localizedDescription)")
            return false
        }
    }

    private func registerNewlyCreatedEntryIfTopLevel(
        fileName: String,
        isDirectory: Bool,
        targetGroupID: UUID?
    ) {
        if !isInSubdirectory {
            let resolvedGroupID: UUID?
            if let targetGroupID, groups.contains(where: { $0.id == targetGroupID }) {
                resolvedGroupID = targetGroupID
            } else if cardMode == .desktopCurated {
                resolvedGroupID = defaultGroupIDForNewStash()
            } else {
                resolvedGroupID = nil
            }

            items.removeAll { $0.fileName == fileName }
            items.append(StashedItem(
                fileName: fileName,
                groupID: resolvedGroupID,
                stashedAt: Date(),
                isDirectory: isDirectory
            ))
            saveState()
        }
        refreshBrowserItems()
    }

    // MARK: - 磁盘同步、自动收纳与批量整理扫描

    /// 与目标目录真实文件同步：保留虚拟分组归类、移除已删除项、绝不隐藏任何用户文件
    public func reconcileWithDisk() {
        guard !isInternalReconciling else { return }
        isInternalReconciling = true
        defer {
            isInternalReconciling = false
            refreshBrowserItems()
        }

        let fm = FileManager.default
        var didMutate = false

        let scanOptions: FileManager.DirectoryEnumerationOptions = cardMode == .directoryMirror
            ? [.skipsPackageDescendants, .skipsHiddenFiles]
            : [.skipsPackageDescendants]

        let contents = (try? fm.contentsOfDirectory(
            at: desktopURL,
            includingPropertiesForKeys: nil,
            options: scanOptions
        )) ?? []

        var diskByName: [String: Bool] = [:]
        for url in contents {
            let name = url.lastPathComponent
            if FileVisibilityService.isIgnoredFileName(name, url: url) { continue }
            diskByName[name] = FileVisibilityService.isAnyDirectory(url)
        }

        let oldItems = items
        var existingByName: [String: StashedItem] = [:]
        for item in oldItems where diskByName[item.fileName] != nil {
            existingByName[item.fileName] = item
        }

        let defaultNewGroupID: UUID? = cardMode == .desktopCurated ? defaultGroupIDForNewStash() : nil
        var synced: [StashedItem] = []

        for (name, isDir) in diskByName.sorted(by: { $0.key < $1.key }) {
            if var existing = existingByName[name] {
                if existing.isDirectory != isDir {
                    existing.isDirectory = isDir
                    didMutate = true
                }
                synced.append(existing)
            } else {
                synced.append(StashedItem(
                    fileName: name,
                    groupID: defaultNewGroupID,
                    stashedAt: Date(),
                    isDirectory: isDir
                ))
                didMutate = true
            }
        }

        if synced.count != oldItems.count || Set(synced.map(\.fileName)) != Set(oldItems.map(\.fileName)) {
            didMutate = true
        }
        items = synced

        // 清理已被删掉的无意义子目录导航栈
        while let last = navigationStack.last, !fm.fileExists(atPath: last.path) {
            navigationStack.removeLast()
        }

        if didMutate {
            saveState()
        }
    }

    /// 启动清理：把早期版本对 ~/Desktop 用户文件设置的 UF_HIDDEN 全部恢复可见
    private func unhideLegacyHiddenItemsOnDesktop() {
        let fm = FileManager.default
        let contents = (try? fm.contentsOfDirectory(
            at: desktopURL,
            includingPropertiesForKeys: nil,
            options: [.skipsPackageDescendants]
        )) ?? []

        for url in contents {
            let name = url.lastPathComponent
            if FileVisibilityService.isIgnoredFileName(name, url: url) { continue }
            if FileVisibilityService.isFileHidden(url) {
                try? FileVisibilityService.setFileHidden(false, at: url)
            }
        }

        for item in items {
            let url = item.resolvedURL(in: desktopURL)
            if fm.fileExists(atPath: url.path) && FileVisibilityService.isFileHidden(url) {
                try? FileVisibilityService.setFileHidden(false, at: url)
            }
        }
    }

    /// 扫描 ~/Desktop 顶层全部非系统条目，供“整理桌面”批量勾选面板展示
    public func scanDesktopCandidates() -> [DesktopCandidateItem] {
        let fm = FileManager.default
        let contents = (try? fm.contentsOfDirectory(
            at: desktopURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsPackageDescendants]
        )) ?? []

        let stashedByName = Dictionary(uniqueKeysWithValues: items.map { ($0.fileName, $0) })

        var candidates: [DesktopCandidateItem] = []
        for url in contents {
            let name = url.lastPathComponent
            if FileVisibilityService.isIgnoredFileName(name, url: url) { continue }

            let stashedRecord = stashedByName[name]
            let isDir = FileVisibilityService.isAnyDirectory(url)
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let modifiedAt = values?.contentModificationDate ?? Date.distantPast

            candidates.append(DesktopCandidateItem(
                fileName: name,
                url: url,
                isDirectory: isDir,
                isStashed: stashedRecord != nil,
                groupID: stashedRecord?.groupID,
                isWhitelisted: whitelistedNames.contains(name),
                modifiedAt: modifiedAt
            ))
        }

        return candidates.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.fileName.localizedStandardCompare(rhs.fileName) == .orderedAscending
        }
    }

    // MARK: - 盒内子目录原地钻取与面包屑导航

    public var isInSubdirectory: Bool {
        !navigationStack.isEmpty
    }

    public var currentBrowsedDirectoryURL: URL {
        navigationStack.last ?? desktopURL
    }

    public func enterFolder(_ folderURL: URL) {
        guard FileVisibilityService.isBrowsableDirectory(folderURL) else { return }
        navigationStack.append(folderURL.standardizedFileURL)
        selectedBrowserItemID = nil
        searchText = ""
        refreshBrowserItems()
    }

    public func goBack() {
        guard !navigationStack.isEmpty else { return }
        navigationStack.removeLast()
        selectedBrowserItemID = nil
        searchText = ""
        refreshBrowserItems()
    }

    public func goToRoot() {
        guard !navigationStack.isEmpty else { return }
        navigationStack.removeAll()
        selectedBrowserItemID = nil
        searchText = ""
        refreshBrowserItems()
    }

    public func goToBreadcrumb(at index: Int) {
        guard index >= 0 && index < navigationStack.count else { return }
        navigationStack = Array(navigationStack.prefix(index + 1))
        selectedBrowserItemID = nil
        searchText = ""
        refreshBrowserItems()
    }

    // MARK: - 视图数据生成与计数统计

    public func itemCount(for groupID: UUID?) -> Int {
        guard let groupID else { return items.count }
        return items.filter { $0.groupID == groupID }.count
    }

    public func topPreviewURLs(limit: Int = 3) -> [URL] {
        let sorted = items.sorted { $0.stashedAt > $1.stashedAt }
        return sorted.prefix(limit).map { $0.resolvedURL(in: desktopURL) }
    }

    public func refreshBrowserItems() {
        let fm = FileManager.default
        var result: [BrowserItem] = []

        if let currentSubdir = navigationStack.last {
            // 子目录浏览模式：读取磁盘当前目录下未隐藏文件
            let contents = (try? fm.contentsOfDirectory(
                at: currentSubdir,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )) ?? []

            for url in contents {
                let name = url.lastPathComponent
                if FileVisibilityService.isIgnoredFileName(name, url: url) { continue }
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let isDir = FileVisibilityService.isAnyDirectory(url)

                result.append(BrowserItem(
                    id: url.path,
                    stashedItemID: nil,
                    url: url,
                    name: name,
                    isDirectory: isDir,
                    groupID: nil,
                    modifiedAt: values?.contentModificationDate ?? Date.distantPast,
                    stashedAt: nil,
                    fileSize: values?.fileSize.map { Int64($0) }
                ))
            }
        } else {
            // 收纳盒顶层模式：按选中虚拟分组过滤
            let filteredRecords = items.filter { item in
                guard let selectedGroupID else { return true }
                return item.groupID == selectedGroupID
            }

            for item in filteredRecords {
                let url = item.resolvedURL(in: desktopURL)
                guard fm.fileExists(atPath: url.path) else { continue }
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let isDir = FileVisibilityService.isAnyDirectory(url)

                result.append(BrowserItem(
                    id: item.id.uuidString,
                    stashedItemID: item.id,
                    url: url,
                    name: item.fileName,
                    isDirectory: isDir,
                    groupID: item.groupID,
                    modifiedAt: values?.contentModificationDate ?? item.stashedAt,
                    stashedAt: item.stashedAt,
                    fileSize: values?.fileSize.map { Int64($0) }
                ))
            }
        }

        // 搜索过滤（支持全拼及拼音首字母）
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearch.isEmpty {
            result = result.filter { searchMatcher.matches(name: $0.name, query: trimmedSearch) }
        }

        // 排序
        result.sort { lhs, rhs in
            switch sortOrder {
            case .foldersFirstName:
                if lhs.isDirectory != rhs.isDirectory {
                    return lhs.isDirectory && !rhs.isDirectory
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .recentModified:
                if lhs.modifiedAt != rhs.modifiedAt {
                    return lhs.modifiedAt > rhs.modifiedAt
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .nameAscending:
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .recentStashed:
                let lDate = lhs.stashedAt ?? lhs.modifiedAt
                let rDate = rhs.stashedAt ?? rhs.modifiedAt
                if lDate != rDate {
                    return lDate > rDate
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }

        browserItems = result
    }

    // MARK: - 背面名片管理与 3D 翻转状态

    public func toggleFlipSide() {
        isFlippedToBack.toggle()
    }

    public func updateBackCardProfile(_ profile: BackCardProfile) {
        backCardProfile = profile
    }

    public func importBackCardImage(from sourceURL: URL, isAvatar: Bool) {
        let prefix = isAvatar ? "avatar" : "bg"
        let oldFile = isAvatar ? backCardProfile.avatarImageFileName : backCardProfile.backgroundImageFileName
        do {
            let savedFileName = try assetManager.importImage(from: sourceURL, prefix: prefix, replacing: oldFile)
            var updated = backCardProfile
            if isAvatar {
                updated.avatarImageFileName = savedFileName
                updated.showAvatar = true
            } else {
                updated.backgroundImageFileName = savedFileName
                updated.backgroundStyle = .customImage
            }
            backCardProfile = updated
            showToast(isAvatar ? "已更新名片头像" : "已更新名片背景图")
        } catch {
            showToast("导入图片失败，请检查文件权限")
        }
    }

    public func clearBackCardImage(isAvatar: Bool) {
        var updated = backCardProfile
        if isAvatar {
            assetManager.removeAsset(fileName: updated.avatarImageFileName)
            updated.avatarImageFileName = nil
        } else {
            assetManager.removeAsset(fileName: updated.backgroundImageFileName)
            updated.backgroundImageFileName = nil
            if updated.backgroundStyle == .customImage {
                updated.backgroundStyle = .frostedAccent
            }
        }
        backCardProfile = updated
    }

    public func resolveBackCardAssetURL(fileName: String?) -> URL? {
        assetManager.resolveAssetURL(fileName: fileName)
    }

    public func cleanupBackCardAssets() {
        assetManager.removeAsset(fileName: backCardProfile.avatarImageFileName)
        assetManager.removeAsset(fileName: backCardProfile.backgroundImageFileName)
    }

    // MARK: - Toast 提示与持久化

    public func showToast(_ message: String, duration: TimeInterval = 2.6) {
        toastDismissWorkItem?.cancel()
        toastMessage = message

        let item = DispatchWorkItem { [weak self] in
            self?.toastMessage = nil
        }
        toastDismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    private func presentOperationToast(for result: StashOperationResult) {
        if result.updatedGroupCount > 0 || result.newlyStashedCount > 0 {
            let total = result.updatedGroupCount + result.newlyStashedCount
            showToast("已将 \(total) 项归类到指定虚拟分组（原路径保持不变）")
        } else if result.rejectedNonDesktopCount > 0 {
            showToast("此卡片实时映射「\(desktopURL.lastPathComponent)」，为保持原路径不变不会移动外部文件", duration: 3.2)
        }
    }

    private func defaultGroupIDForNewStash() -> UUID? {
        groups.first(where: { $0.id == StashGroup.defaultUnsortedID })?.id ?? groups.first?.id
    }

    private func saveState() {
        let snapshot = AppPersistedState(
            groups: groups,
            items: items,
            whitelistedNames: Array(whitelistedNames).sorted(),
            isTemporaryReveal: isTemporaryReveal,
            isPinned: isPinned,
            autoStashFolders: autoStashFolders,
            autoStashFiles: autoStashFiles,
            sortOrder: sortOrder,
            viewMode: viewMode,
            hotKey: hotKey,
            collapsedOrigin: collapsedOrigin,
            expandedSize: expandedSize,
            isFlippedToBack: isFlippedToBack,
            backCardProfile: backCardProfile
        )

        do {
            let parent = stateFileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: stateFileURL, options: .atomic)
        } catch {
            // 持久化失败不崩溃主线程
        }
    }

    private static func loadState(from url: URL) -> AppPersistedState {
        guard let data = try? Data(contentsOf: url) else {
            return AppPersistedState()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(AppPersistedState.self, from: data)) ?? AppPersistedState()
    }
}
