import DesktopStashCore
import Foundation

struct VerificationError: Error, CustomStringConvertible {
    let description: String
}

func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw VerificationError(description: "ASSERTION FAILED: \(message)")
    }
}

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw VerificationError(description: "ASSERTION FAILED: \(message) (actual: \(actual), expected: \(expected))")
    }
}

@MainActor
func runAllTests() async throws {
    let fm = FileManager.default
    let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
    let sandboxRoot = cwd.appendingPathComponent("temp/verify-sandbox", isDirectory: true)
    let fakeDesktop = sandboxRoot.appendingPathComponent("Desktop", isDirectory: true)
    let externalDir = sandboxRoot.appendingPathComponent("ExternalDocs", isDirectory: true)
    let stateFile = sandboxRoot.appendingPathComponent("state.json", isDirectory: false)

    // 确保沙箱全新
    if fm.fileExists(atPath: sandboxRoot.path) {
        try fm.removeItem(at: sandboxRoot)
    }
    try fm.createDirectory(at: fakeDesktop, withIntermediateDirectories: true)
    try fm.createDirectory(at: externalDir, withIntermediateDirectories: true)

    defer {
        try? fm.removeItem(at: sandboxRoot)
    }

    // 准备测试数据：模拟桌面文件夹、子目录与外部文件
    let folderA = fakeDesktop.appendingPathComponent("收纳项目", isDirectory: true)
    let subFolderA = folderA.appendingPathComponent("子目录Data", isDirectory: true)
    let subFileA = subFolderA.appendingPathComponent("experiment.txt", isDirectory: false)
    let folderB = fakeDesktop.appendingPathComponent("论文实验", isDirectory: true)
    let fileC = fakeDesktop.appendingPathComponent("待办清单.md", isDirectory: false)
    let officeLock = fakeDesktop.appendingPathComponent("~$自我介绍.docx", isDirectory: false)
    let externalFile = externalDir.appendingPathComponent("outside.txt", isDirectory: false)

    try fm.createDirectory(at: subFolderA, withIntermediateDirectories: true)
    try "hello world".write(to: subFileA, atomically: true, encoding: .utf8)
    try fm.createDirectory(at: folderB, withIntermediateDirectories: true)
    try "- task 1".write(to: fileC, atomically: true, encoding: .utf8)
    try "lock".write(to: officeLock, atomically: true, encoding: .utf8)
    try "outside".write(to: externalFile, atomically: true, encoding: .utf8)

    // 人为模拟早期版本留下的 UF_HIDDEN 标志与 Office 临时锁文件
    try FileVisibilityService.setFileHidden(true, at: folderA)
    try FileVisibilityService.setFileHidden(true, at: officeLock)

    let store = DesktopStashStore(desktopURL: fakeDesktop, stateFileURL: stateFile, enableWatcher: false)

    // 测试 1：旧版 UF_HIDDEN 自动恢复可见（访达原样可见）+ 过滤 ~$ 锁文件 + 默认自动同步全量桌面
    try assertTrue(!FileVisibilityService.isFileHidden(folderA), "启动后必须自动清除旧版 UF_HIDDEN，保证访达桌面原样可见")
    try assertTrue(!store.items.contains(where: { $0.fileName == "~$自我介绍.docx" }), "~$ 临时锁文件必须被忽略")
    try assertEqual(Set(store.items.map(\.fileName)), Set(["收纳项目", "论文实验", "待办清单.md"]), "桌面全量非忽略文件应实时同步入列表")

    // 测试 2：归类到虚拟分组并拦截外部路径（且绝不写入 UF_HIDDEN）
    let projectGroup = store.groups.first(where: { $0.name == "项目" })
    try assertTrue(projectGroup != nil, "应存在默认「项目」分组")

    let stashRes = store.stash(urls: [folderA, externalFile], intoGroup: projectGroup?.id)
    try assertEqual(stashRes.updatedGroupCount, 1, "应更新 1 个桌面项的虚拟分组")
    try assertEqual(stashRes.rejectedNonDesktopCount, 1, "应拦截 1 个非桌面外部文件")

    try assertTrue(!FileVisibilityService.isFileHidden(folderA), "归类后 folderA 的 UF_HIDDEN 必须始终为 false（访达可见）")
    try assertTrue(fm.fileExists(atPath: folderA.path), "folderA 物理路径必须完全保留在 Desktop 下")
    try assertEqual(try String(contentsOf: subFileA, encoding: .utf8), "hello world", "内部子文件应可正常读写")
    try assertTrue(!FileVisibilityService.isFileHidden(externalFile), "外部文件绝不能被设置 UF_HIDDEN")
    try assertTrue(fm.fileExists(atPath: externalFile.path), "外部文件绝不能被移动")

    // 测试 3：中文拼音与首字母搜索
    store.selectedGroupID = nil
    store.searchText = "sn"
    try assertEqual(store.browserItems.map(\.name), ["收纳项目"], "拼音首字母 'sn' 应命中「收纳项目」")
    store.searchText = "lunwen"
    try assertEqual(store.browserItems.map(\.name), ["论文实验"], "全拼 'lunwen' 应命中「论文实验」")
    store.searchText = ""

    // 测试 4：子目录钻取 API（核心层保持向后可用）
    store.enterFolder(folderA)
    try assertTrue(store.isInSubdirectory, "进入 folderA 后应处于子目录状态")
    try assertEqual(store.browserItems.map(\.name), ["子目录Data"], "folderA 内部应列出「子目录Data」")
    store.goToRoot()
    try assertTrue(!store.isInSubdirectory, "返回根目录后应退出子目录状态")

    // 测试 5：虚拟分组增删改、开关切换与绝不隐藏原文件校验
    let createdGroup = store.createGroup(name: "归档测试")
    try assertTrue(createdGroup != nil, "应成功新建虚拟分组")
    let itemB = store.items.first(where: { $0.fileName == "论文实验" })
    try assertTrue(itemB != nil, "应存在论文实验记录")
    store.moveItem(itemID: itemB!.id, toGroup: createdGroup!.id)
    store.selectedGroupID = createdGroup!.id
    try assertEqual(store.browserItems.map(\.name), ["论文实验"], "切到「归档测试」应显示论文实验")

    store.setTemporaryReveal(true)
    try assertTrue(store.isTemporaryReveal, "应切换为壁纸图标显隐状态")
    try assertEqual(store.items.count, 3, "显隐切换不应丢失任何收纳元数据")
    store.setTemporaryReveal(false)
    try assertTrue(!FileVisibilityService.isFileHidden(folderA), "隐藏壁纸图标后访达文件自身仍必须保持可见")

    store.deleteGroup(id: createdGroup!.id)
    try assertTrue(store.items.contains(where: { $0.fileName == "论文实验" }), "删除分组后原文件记录不能丢失")
    try assertTrue(!FileVisibilityService.isFileHidden(folderB), "删除分组后原文件依然保持访达可见")

    // 测试 6：新文件自动进入「待整理」，移出分组归入待整理
    let itemA = store.items.first(where: { $0.fileName == "收纳项目" })!
    store.unstash(itemID: itemA.id)
    try assertTrue(!FileVisibilityService.isFileHidden(folderA), "移出分组后文件保持可见")
    try assertEqual(store.items.first(where: { $0.fileName == "收纳项目" })?.groupID, StashGroup.defaultUnsortedID, "移出分组后应归入「待整理」")

    let newFolder = fakeDesktop.appendingPathComponent("新建桌面文件夹", isDirectory: true)
    try fm.createDirectory(at: newFolder, withIntermediateDirectories: true)
    store.reconcileWithDisk()
    try assertTrue(!FileVisibilityService.isFileHidden(newFolder), "新建桌面文件夹在访达必须保持可见")
    let autoItem = store.items.first(where: { $0.fileName == "新建桌面文件夹" })
    try assertEqual(autoItem?.groupID, StashGroup.defaultUnsortedID, "新建桌面文件夹应自动出现在「待整理」分组")

    // 测试 7：持久化重载与外部删除自愈清理
    try fm.removeItem(at: newFolder)
    let reloadedStore = DesktopStashStore(desktopURL: fakeDesktop, stateFileURL: stateFile, enableWatcher: false)
    try assertTrue(!reloadedStore.items.contains(where: { $0.fileName == "新建桌面文件夹" }), "外部已删除的文件夹重载后应自动清理")
    try assertTrue(reloadedStore.items.contains(where: { $0.fileName == "论文实验" }), "重载后保留有效项目")

    // 测试 8：展开尺寸持久化与旧版无 expandedSize JSON 向后兼容
    let legacyJSON = """
    {
      "groups": [],
      "items": [],
      "whitelistedNames": [],
      "isTemporaryReveal": false,
      "isPinned": false,
      "autoStashFolders": false,
      "autoStashFiles": false,
      "sortOrder": "foldersFirstName",
      "viewMode": "grid",
      "hotKey": { "keyCode": 2, "carbonModifiers": 6144 }
    }
    """
    let legacyState = try JSONDecoder().decode(AppPersistedState.self, from: Data(legacyJSON.utf8))
    try assertTrue(legacyState.expandedSize == nil, "缺失 expandedSize 字段的旧版 JSON 应兼容解码且 expandedSize 为 nil")

    reloadedStore.expandedSize = CodableSize(width: 420, height: 720)
    let sizeReloadedStore = DesktopStashStore(desktopURL: fakeDesktop, stateFileURL: stateFile, enableWatcher: false)
    try assertEqual(sizeReloadedStore.expandedSize, CodableSize(width: 420, height: 720), "重载后应精确恢复自定义的展开面板尺寸")

    // 测试 9：恢复壁纸原生图标并保留已有分组数据
    sizeReloadedStore.restoreAllToDesktop()
    try assertTrue(sizeReloadedStore.isTemporaryReveal, "恢复壁纸图标后 isTemporaryReveal 应为 true")
    try assertEqual(sizeReloadedStore.items.count, 3, "恢复壁纸图标不应清空已有整理记录")
    try assertTrue(!FileVisibilityService.isFileHidden(folderB), "恢复后 folderB 保持访达可见")
    try assertTrue(!FileVisibilityService.isFileHidden(fileC), "恢复后 fileC 保持访达可见")

    // 测试 10：双显示器屏幕归属与展开不跨屏几何校验
    let primaryFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let primaryVisible = CGRect(x: 0, y: 38, width: 1512, height: 912)
    let rightSecondaryFrame = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
    let rightSecondaryVisible = CGRect(x: 1512, y: 0, width: 1920, height: 1055)
    let leftSecondaryFrame = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
    let leftSecondaryVisible = CGRect(x: -1920, y: 0, width: 1920, height: 1055)

    let dualRightScreens = [primaryFrame, rightSecondaryFrame]
    let mainCardRect = CGRect(x: 17, y: 481, width: 246, height: 74)
    try assertEqual(ScreenGeometry.bestScreenIndex(for: mainCardRect, in: dualRightScreens), 0, "主屏上的卡片必须匹配主屏索引 0")

    let mainExpandedNarrow = ScreenGeometry.expandedFrame(
        fromCollapsedRect: mainCardRect,
        expandedSize: CGSize(width: 340, height: 549),
        in: primaryVisible
    )
    try assertTrue(primaryFrame.contains(mainExpandedNarrow), "主屏窄条展开后必须完全落在主屏内")

    let mainExpandedDefault = ScreenGeometry.expandedFrame(
        fromCollapsedRect: mainCardRect,
        expandedSize: CGSize(width: 660, height: 484),
        in: primaryVisible
    )
    try assertTrue(primaryFrame.contains(mainExpandedDefault), "主屏默认大小展开后必须完全落在主屏内")

    let dualLeftScreens = [primaryFrame, leftSecondaryFrame]
    let leftSecCard = CGRect(x: -1200, y: 500, width: 246, height: 74)
    try assertEqual(ScreenGeometry.bestScreenIndex(for: leftSecCard, in: dualLeftScreens), 1, "左侧副屏上的卡片必须匹配索引 1")
    let leftSecExpanded = ScreenGeometry.expandedFrame(
        fromCollapsedRect: leftSecCard,
        expandedSize: CGSize(width: 660, height: 484),
        in: leftSecondaryVisible
    )
    try assertTrue(leftSecondaryFrame.contains(leftSecExpanded), "副屏上的卡片展开后必须严格留在副屏内")

    let rightSecCard = CGRect(x: 1700, y: 600, width: 246, height: 74)
    try assertEqual(ScreenGeometry.bestScreenIndex(for: rightSecCard, in: dualRightScreens), 1, "右侧副屏上的卡片必须匹配索引 1")
    let rightSecExpanded = ScreenGeometry.expandedFrame(
        fromCollapsedRect: rightSecCard,
        expandedSize: CGSize(width: 420, height: 600),
        in: rightSecondaryVisible
    )
    try assertTrue(rightSecondaryFrame.contains(rightSecExpanded), "右侧副屏展开后必须严格留在右侧副屏内")

    let disconnectedCard = CGRect(x: 4000, y: 200, width: 246, height: 74)
    try assertTrue(ScreenGeometry.bestScreenIndex(for: disconnectedCard, in: dualRightScreens) == nil, "外接屏断开后离屏坐标应返回 nil 交由主屏回退")

    // 测试 11：多卡片注册表迁移、自定义目录实时映射（零 UF_HIDDEN 修改）与安全移除卡片
    let registryBase = sandboxRoot.appendingPathComponent("AppSupport", isDirectory: true)
    try fm.createDirectory(at: registryBase, withIntermediateDirectories: true)
    let legacyDesktopState = registryBase.appendingPathComponent("state.json", isDirectory: false)
    try fm.copyItem(at: stateFile, to: legacyDesktopState)

    let registry = CardRegistryStore(baseDirectoryURL: registryBase, desktopDirectoryURL: fakeDesktop)
    try assertEqual(registry.cards.count, 1, "已有 state.json 迁移后应生成 1 张内置主桌面卡")
    try assertEqual(registry.cards.first?.mode, .desktopCurated, "默认主卡应为 desktopCurated")
    try assertEqual(registry.cards.first?.stateFileName, "state.json", "默认主卡应继承 state.json")

    let customDir = sandboxRoot.appendingPathComponent("CustomWorkspace", isDirectory: true)
    let customSubDir = customDir.appendingPathComponent("课题实验", isDirectory: true)
    let customDoc = customDir.appendingPathComponent("paper.pdf", isDirectory: false)
    try fm.createDirectory(at: customSubDir, withIntermediateDirectories: true)
    try "pdf-bytes".write(to: customDoc, atomically: true, encoding: .utf8)

    let addResult = registry.addDirectoryCard(
        directoryURL: customDir,
        title: "科研工作区",
        accentTheme: .teal,
        iconName: "flask.fill"
    )
    guard case .success(let customCard) = addResult else {
        throw VerificationError(description: "新建自定义路径卡片失败")
    }
    try assertEqual(customCard.mode, .directoryMirror, "自定义路径卡应为 directoryMirror")

    // 重复绑定同一路径或 ~/Desktop 应拦截
    let dupCustom = registry.addDirectoryCard(directoryURL: customDir, title: "重复")
    guard case .failure(.duplicateDirectory(let dupDesc)) = dupCustom, dupDesc.id == customCard.id else {
        throw VerificationError(description: "重复添加相同路径应返回 duplicateDirectory")
    }
    let dupDesktop = registry.addDirectoryCard(directoryURL: fakeDesktop, title: "重复桌面")
    guard case .failure(.duplicateDirectory) = dupDesktop else {
        throw VerificationError(description: "重复添加 ~/Desktop 应返回 duplicateDirectory")
    }

    let mirrorStore = DesktopStashStore(
        desktopURL: customCard.directoryURL,
        stateFileURL: registry.stateFileURL(for: customCard),
        cardMode: .directoryMirror,
        enableWatcher: false
    )
    try assertEqual(Set(mirrorStore.browserItems.map(\.name)), Set(["课题实验", "paper.pdf"]), "自定义路径卡应自动实时列出全部项")
    try assertTrue(!FileVisibilityService.isFileHidden(customSubDir), "自定义路径卡绝不能隐藏子目录")
    try assertTrue(!FileVisibilityService.isFileHidden(customDoc), "自定义路径卡绝不能隐藏文件")

    // 虚拟分组归类并持久化重载
    let focusGroup = mirrorStore.groups.first(where: { $0.name == "重点" })!
    let targetItem = mirrorStore.items.first(where: { $0.fileName == "课题实验" })!
    mirrorStore.moveItem(itemID: targetItem.id, toGroup: focusGroup.id)
    mirrorStore.selectedGroupID = focusGroup.id
    try assertEqual(mirrorStore.browserItems.map(\.name), ["课题实验"], "自定义路径卡应支持虚拟分组过滤")

    // 移除卡片不得删除真实磁盘文件
    let removedOK = registry.removeCard(id: customCard.id)
    try assertTrue(removedOK, "应允许移除自定义目录卡片")
    try assertTrue(!registry.removeCard(id: StashCardDescriptor.defaultDesktopCardID), "内置桌面主卡禁止删除")
    try assertTrue(fm.fileExists(atPath: customSubDir.path) && fm.fileExists(atPath: customDoc.path), "移除卡片后原目录及内部文件必须 100% 完好无损")

    // MARK: - Test 12: 背面名片持久化、旧版 JSON 向下兼容与资源拷贝清理
    let legacyBackStateURL = sandboxRoot.appendingPathComponent("legacy-back-state.json")
    let legacyBackCardJSON = """
    {
      "autoStashFiles": false,
      "autoStashFolders": false,
      "groups": [],
      "hotKey": { "keyCode": 49, "modifiers": 2048 },
      "isPinned": false,
      "isTemporaryReveal": false,
      "items": [],
      "sortOrder": "nameAsc",
      "viewMode": "grid",
      "whitelistedNames": []
    }
    """
    try legacyBackCardJSON.write(to: legacyBackStateURL, atomically: true, encoding: .utf8)

    let backCardStore = DesktopStashStore(
        desktopURL: fakeDesktop,
        stateFileURL: legacyBackStateURL,
        manageSystemDesktopIcons: false,
        enableWatcher: false
    )
    try assertTrue(!backCardStore.isFlippedToBack, "旧版 state.json 解码后默认应在正面")
    try assertEqual(backCardStore.backCardProfile.displayName, "我的桌面空间", "旧版 state.json 缺失背面配置时应自动初始化默认名片名称")

    // 更新名片内容、标签并翻到背面
    var customProfile = backCardStore.backCardProfile
    customProfile.displayName = "Dr. ZJJ"
    customProfile.subtitle = "AI Systems & Research"
    customProfile.bio = "Less noise, more signal."
    customProfile.backgroundStyle = BackCardBackgroundStyle.presetGradient
    customProfile.gradientPreset = BackCardGradientPreset.emerald
    customProfile.showClockAndDate = true
    customProfile.tags = [
        BackCardTag(label: "Email", copyValue: "zjj@example.edu"),
        BackCardTag(label: "GitHub", copyValue: "github.com/cyfcyfff")
    ]
    backCardStore.updateBackCardProfile(customProfile)
    backCardStore.toggleFlipSide()
    try assertTrue(backCardStore.isFlippedToBack, "toggleFlipSide 应翻转至背面")

    // 测试图片导入、替换自动删旧文件与卡片清理不碰原图
    let srcAvatar1 = sandboxRoot.appendingPathComponent("source-avatar-1.png")
    let srcAvatar2 = sandboxRoot.appendingPathComponent("source-avatar-2.png")
    let srcBg = sandboxRoot.appendingPathComponent("source-bg.jpg")
    try Data("fake-png-1".utf8).write(to: srcAvatar1)
    try Data("fake-png-2".utf8).write(to: srcAvatar2)
    try Data("fake-jpg-bg".utf8).write(to: srcBg)

    backCardStore.importBackCardImage(from: srcAvatar1, isAvatar: true)
    let firstAvatarName = backCardStore.backCardProfile.avatarImageFileName
    let firstAvatarURL = backCardStore.resolveBackCardAssetURL(fileName: firstAvatarName)
    try assertTrue(firstAvatarURL != nil, "导入头像后应能在 assets 目录解析到拷贝文件")

    // 替换头像应清理旧拷贝
    backCardStore.importBackCardImage(from: srcAvatar2, isAvatar: true)
    let secondAvatarName = backCardStore.backCardProfile.avatarImageFileName
    try assertTrue(secondAvatarName != nil && secondAvatarName != firstAvatarName, "替换头像应生成新文件名")
    try assertTrue(backCardStore.resolveBackCardAssetURL(fileName: firstAvatarName) == nil, "替换头像后旧拷贝应被自动清理")
    try assertTrue(backCardStore.resolveBackCardAssetURL(fileName: secondAvatarName) != nil, "新头像拷贝应存在")

    // 导入背景图应自动切换到 customImage 模式
    backCardStore.importBackCardImage(from: srcBg, isAvatar: false)
    let savedBgName = backCardStore.backCardProfile.backgroundImageFileName
    try assertEqual(backCardStore.backCardProfile.backgroundStyle, BackCardBackgroundStyle.customImage, "导入背景图应自动切换背景类型为 customImage")
    try assertTrue(backCardStore.resolveBackCardAssetURL(fileName: savedBgName) != nil, "导入的背景图拷贝应存在")

    // 重新从磁盘加载，验证完整持久化
    let reloadedBackStore = DesktopStashStore(
        desktopURL: fakeDesktop,
        stateFileURL: legacyBackStateURL,
        manageSystemDesktopIcons: false,
        enableWatcher: false
    )
    try assertTrue(reloadedBackStore.isFlippedToBack, "重载后应保留翻转到背面的状态")
    try assertEqual(reloadedBackStore.backCardProfile.displayName, "Dr. ZJJ", "重载后应保留自定义名片标题")
    try assertEqual(reloadedBackStore.backCardProfile.tags.count, 2, "重载后应保留底部自定义标签")
    try assertEqual(reloadedBackStore.backCardProfile.backgroundStyle, BackCardBackgroundStyle.customImage, "重载后应保留自定义背景图模式")
    try assertEqual(reloadedBackStore.backCardProfile.avatarImageFileName, secondAvatarName, "重载后应保留头像资源文件名")
    try assertEqual(reloadedBackStore.backCardProfile.backgroundImageFileName, savedBgName, "重载后应保留背景图资源文件名")

    // 清理卡片资源仅删除 assets 拷贝，绝不影响用户原文件
    reloadedBackStore.cleanupBackCardAssets()
    try assertTrue(reloadedBackStore.resolveBackCardAssetURL(fileName: secondAvatarName) == nil, "cleanupBackCardAssets 应删除头像拷贝")
    try assertTrue(reloadedBackStore.resolveBackCardAssetURL(fileName: savedBgName) == nil, "cleanupBackCardAssets 应删除背景图拷贝")
    try assertTrue(fm.fileExists(atPath: srcAvatar1.path) && fm.fileExists(atPath: srcAvatar2.path) && fm.fileExists(atPath: srcBg.path), "清理卡片资源绝不得删除用户原图")

    // MARK: - Test 13: 面板内新建文件 / 文件夹（自动归入分组、防非法/重名）与安全移到废纸篓
    let newEntryGroup = reloadedBackStore.createGroup(name: "新建测试组")!
    let newFolderURL = reloadedBackStore.createNewFolder(named: "新建测试目录", inGroup: newEntryGroup.id)
    try assertTrue(newFolderURL != nil && fm.fileExists(atPath: newFolderURL!.path), "应在目标目录创建真实文件夹")
    try assertTrue(reloadedBackStore.items.contains(where: { $0.fileName == "新建测试目录" && $0.groupID == newEntryGroup.id }), "新建文件夹应自动归入指定虚拟分组")

    let newFileURL = reloadedBackStore.createNewFile(named: "随手记.md", inGroup: newEntryGroup.id)
    try assertTrue(newFileURL != nil && fm.fileExists(atPath: newFileURL!.path), "应在目标目录创建真实文件")
    try assertTrue(reloadedBackStore.items.contains(where: { $0.fileName == "随手记.md" && $0.groupID == newEntryGroup.id }), "新建文件应自动归入指定虚拟分组")

    // 非法名称与重名拦截
    try assertTrue(reloadedBackStore.createNewFile(named: "bad/name.txt") == nil, "包含斜杠的非法文件名必须被拦截")
    try assertTrue(reloadedBackStore.createNewFolder(named: "新建测试目录") == nil, "重名文件夹必须被拦截")

    // 安全移到废纸篓并同步移除索引
    let trashedFile = reloadedBackStore.trashItem(at: newFileURL!)
    let trashedFolder = reloadedBackStore.trashItem(at: newFolderURL!)
    try assertTrue(trashedFile && !fm.fileExists(atPath: newFileURL!.path), "trashItem 应将新建文件移出目标目录")
    try assertTrue(trashedFolder && !fm.fileExists(atPath: newFolderURL!.path), "trashItem 应将新建文件夹移出目标目录")
    try assertTrue(!reloadedBackStore.items.contains(where: { $0.fileName == "随手记.md" || $0.fileName == "新建测试目录" }), "移到废纸篓后应同步从索引中移除")

    print("✅ DesktopStashVerify: ALL 13 CORE TEST SUITES PASSED")
}

Task { @MainActor in
    do {
        try await runAllTests()
        exit(0)
    } catch {
        fputs("❌ \(error)\n", stderr)
        exit(1)
    }
}

RunLoop.main.run()
