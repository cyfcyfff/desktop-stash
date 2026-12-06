import Foundation

/// 虚拟分组模型（仅元数据归类，绝不在桌面创建物理子目录）
public struct StashGroup: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var iconName: String
    public var sortOrder: Int

    public init(id: UUID = UUID(), name: String, iconName: String = "folder.fill", sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.sortOrder = sortOrder
    }

    public static let defaultUnsortedID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!

    public static func defaultGroups() -> [StashGroup] {
        [
            StashGroup(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                name: "项目",
                iconName: "hammer.fill",
                sortOrder: 0
            ),
            StashGroup(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                name: "科研/文档",
                iconName: "doc.text.fill",
                sortOrder: 1
            ),
            StashGroup(
                id: defaultUnsortedID,
                name: "待整理",
                iconName: "tray.full.fill",
                sortOrder: 2
            )
        ]
    }

    public static func defaultMirrorGroups() -> [StashGroup] {
        [
            StashGroup(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!,
                name: "重点",
                iconName: "star.fill",
                sortOrder: 0
            ),
            StashGroup(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000012")!,
                name: "待处理",
                iconName: "clock.fill",
                sortOrder: 1
            )
        ]
    }
}

/// 收纳卡片的工作模式
public enum StashCardMode: String, Codable, Hashable, Sendable {
    /// 桌面收纳主卡模式：仅针对 ~/Desktop 顶层按需设置 UF_HIDDEN 隐藏原生桌面图标
    case desktopCurated
    /// 自定义目录实时映射模式：直接映射目标目录所有文件与文件夹，绝不改变文件隐藏属性
    case directoryMirror
}

/// 卡片视觉主题强调色
public enum CardAccentTheme: String, Codable, CaseIterable, Sendable {
    case blue
    case indigo
    case teal
    case green
    case orange
    case pink
    case purple

    public var displayName: String {
        switch self {
        case .blue: return "海蓝"
        case .indigo: return "靛青"
        case .teal: return "青绿"
        case .green: return "翠绿"
        case .orange: return "琥珀"
        case .pink: return "绯粉"
        case .purple: return "紫罗兰"
        }
    }
}

/// 单张桌面收纳卡片的元数据描述
public struct StashCardDescriptor: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var directoryPath: String
    public var mode: StashCardMode
    public var accentTheme: CardAccentTheme
    public var iconName: String
    public var stateFileName: String
    public var createdAt: Date

    public static let defaultDesktopCardID = UUID(uuidString: "00000000-0000-0000-0000-000000000100")!

    public init(
        id: UUID = UUID(),
        title: String,
        directoryPath: String,
        mode: StashCardMode,
        accentTheme: CardAccentTheme = .blue,
        iconName: String = "archivebox.fill",
        stateFileName: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.directoryPath = directoryPath
        self.mode = mode
        self.accentTheme = accentTheme
        self.iconName = iconName
        self.stateFileName = stateFileName
        self.createdAt = createdAt
    }

    public var directoryURL: URL {
        URL(fileURLWithPath: directoryPath, isDirectory: true)
    }

    public var abbreviatedPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if directoryPath == home {
            return "~"
        }
        if directoryPath.hasPrefix(home + "/") {
            return "~" + directoryPath.dropFirst(home.count)
        }
        return directoryPath
    }
}

/// 已收纳的桌面顶层项目记录（通过动态拼接桌面路径确保真实路径 100% 不变）
public struct StashedItem: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var fileName: String
    public var groupID: UUID?
    public var stashedAt: Date
    public var isDirectory: Bool

    public init(
        id: UUID = UUID(),
        fileName: String,
        groupID: UUID? = nil,
        stashedAt: Date = Date(),
        isDirectory: Bool
    ) {
        self.id = id
        self.fileName = fileName
        self.groupID = groupID
        self.stashedAt = stashedAt
        self.isDirectory = isDirectory
    }

    /// 返回该项在原生桌面目录中的真实物理路径
    public func resolvedURL(in desktopURL: URL) -> URL {
        desktopURL.appendingPathComponent(fileName, isDirectory: isDirectory)
    }
}

/// 全局呼出快捷键配置（基于 Carbon keyCode 与修饰键掩码）
public struct HotKeyConfig: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    // Carbon: cmdKey=256, shiftKey=512, optionKey=2048, controlKey=4096
    // 默认: Control + Option + D (kVK_ANSI_D = 2, controlKey | optionKey = 6144)
    public static let defaultConfig = HotKeyConfig(keyCode: 2, carbonModifiers: 6144)

    public var displayString: String {
        var result = ""
        if (carbonModifiers & 4096) != 0 { result += "⌃" }
        if (carbonModifiers & 2048) != 0 { result += "⌥" }
        if (carbonModifiers & 512) != 0 { result += "⇧" }
        if (carbonModifiers & 256) != 0 { result += "⌘" }
        result += Self.keyCodeToString(keyCode)
        return result
    }

    public static func keyCodeToString(_ keyCode: UInt32) -> String {
        keyNameMap[keyCode] ?? "Key(\(keyCode))"
    }

    private static let keyNameMap: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`",
        51: "⌫", 53: "⎋",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
}

public enum ItemSortOrder: String, Codable, CaseIterable, Sendable {
    case foldersFirstName = "foldersFirstName"
    case recentModified = "recentModified"
    case nameAscending = "nameAscending"
    case recentStashed = "recentStashed"

    public var title: String {
        switch self {
        case .foldersFirstName: return "文件夹优先"
        case .recentModified: return "最近修改"
        case .nameAscending: return "名称 A-Z"
        case .recentStashed: return "最近收纳"
        }
    }
}

public enum PanelViewMode: String, Codable, CaseIterable, Sendable {
    case grid
    case list
}

public struct CodablePoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct CodableSize: Codable, Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// 背面名片背景类型
public enum BackCardBackgroundStyle: String, Codable, CaseIterable, Sendable {
    case frostedAccent
    case presetGradient
    case customImage

    public var displayName: String {
        switch self {
        case .frostedAccent: return "通透毛玻璃"
        case .presetGradient: return "精选渐变"
        case .customImage: return "自定义图片"
        }
    }
}

/// 背面名片内置渐变风格预设
public enum BackCardGradientPreset: String, Codable, CaseIterable, Sendable {
    case aurora
    case sunset
    case emerald
    case indigo
    case slate
    case rose

    public var displayName: String {
        switch self {
        case .aurora: return "午夜极光"
        case .sunset: return "暖日落霞"
        case .emerald: return "森系青岚"
        case .indigo: return "星云靛紫"
        case .slate: return "极简石墨"
        case .rose: return "樱粉晨光"
        }
    }
}

/// 背面名片底部可点击一键复制的标签胶囊
public struct BackCardTag: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var label: String
    public var copyValue: String

    public init(id: UUID = UUID(), label: String, copyValue: String = "") {
        self.id = id
        self.label = label
        self.copyValue = copyValue
    }

    public var effectiveCopyText: String {
        let trimmed = copyValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? label : trimmed
    }
}

/// 每张桌面收纳卡片独立的背面名片自定义配置
public struct BackCardProfile: Codable, Equatable, Sendable {
    public var displayName: String
    public var subtitle: String
    public var bio: String
    public var showAvatar: Bool
    public var avatarImageFileName: String?
    public var avatarSymbol: String
    public var backgroundStyle: BackCardBackgroundStyle
    public var gradientPreset: BackCardGradientPreset
    public var backgroundImageFileName: String?
    public var backgroundBlur: Double
    public var backgroundDimming: Double
    public var showClockAndDate: Bool
    public var tags: [BackCardTag]

    public init(
        displayName: String = "我的桌面空间",
        subtitle: String = "macOS 桌面整理与工作台",
        bio: String = "保持桌面整洁，专注当下每一件事。",
        showAvatar: Bool = true,
        avatarImageFileName: String? = nil,
        avatarSymbol: String = "sparkles",
        backgroundStyle: BackCardBackgroundStyle = .frostedAccent,
        gradientPreset: BackCardGradientPreset = .aurora,
        backgroundImageFileName: String? = nil,
        backgroundBlur: Double = 6,
        backgroundDimming: Double = 0.28,
        showClockAndDate: Bool = false,
        tags: [BackCardTag] = []
    ) {
        self.displayName = displayName
        self.subtitle = subtitle
        self.bio = bio
        self.showAvatar = showAvatar
        self.avatarImageFileName = avatarImageFileName
        self.avatarSymbol = avatarSymbol
        self.backgroundStyle = backgroundStyle
        self.gradientPreset = gradientPreset
        self.backgroundImageFileName = backgroundImageFileName
        self.backgroundBlur = backgroundBlur
        self.backgroundDimming = backgroundDimming
        self.showClockAndDate = showClockAndDate
        self.tags = tags
    }

    public static func defaultProfile(forTitle title: String) -> BackCardProfile {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = cleanTitle.isEmpty ? "我的桌面空间" : cleanTitle
        return BackCardProfile(displayName: display)
    }
}

/// 持久化到 Application Support 的应用完整状态
public struct AppPersistedState: Codable, Sendable {
    public var groups: [StashGroup]
    public var items: [StashedItem]
    public var whitelistedNames: [String]
    public var isTemporaryReveal: Bool
    public var isPinned: Bool
    public var autoStashFolders: Bool
    public var autoStashFiles: Bool
    public var sortOrder: ItemSortOrder
    public var viewMode: PanelViewMode
    public var hotKey: HotKeyConfig
    public var collapsedOrigin: CodablePoint?
    public var expandedSize: CodableSize?
    public var isFlippedToBack: Bool?
    public var backCardProfile: BackCardProfile?

    public init(
        groups: [StashGroup] = StashGroup.defaultGroups(),
        items: [StashedItem] = [],
        whitelistedNames: [String] = [],
        isTemporaryReveal: Bool = false,
        isPinned: Bool = false,
        autoStashFolders: Bool = false,
        autoStashFiles: Bool = false,
        sortOrder: ItemSortOrder = .foldersFirstName,
        viewMode: PanelViewMode = .grid,
        hotKey: HotKeyConfig = .defaultConfig,
        collapsedOrigin: CodablePoint? = nil,
        expandedSize: CodableSize? = nil,
        isFlippedToBack: Bool? = nil,
        backCardProfile: BackCardProfile? = nil
    ) {
        self.groups = groups
        self.items = items
        self.whitelistedNames = whitelistedNames
        self.isTemporaryReveal = isTemporaryReveal
        self.isPinned = isPinned
        self.autoStashFolders = autoStashFolders
        self.autoStashFiles = autoStashFiles
        self.sortOrder = sortOrder
        self.viewMode = viewMode
        self.hotKey = hotKey
        self.collapsedOrigin = collapsedOrigin
        self.expandedSize = expandedSize
        self.isFlippedToBack = isFlippedToBack
        self.backCardProfile = backCardProfile
    }
}

/// 展开面板中统一呈现的项目（支持顶层已收纳项和子目录内真实磁盘项）
public struct BrowserItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let stashedItemID: UUID?
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let groupID: UUID?
    public let modifiedAt: Date
    public let stashedAt: Date?
    public let fileSize: Int64?

    public init(
        id: String,
        stashedItemID: UUID?,
        url: URL,
        name: String,
        isDirectory: Bool,
        groupID: UUID?,
        modifiedAt: Date,
        stashedAt: Date?,
        fileSize: Int64?
    ) {
        self.id = id
        self.stashedItemID = stashedItemID
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.groupID = groupID
        self.modifiedAt = modifiedAt
        self.stashedAt = stashedAt
        self.fileSize = fileSize
    }
}

/// 批量整理弹窗中的桌面扫描候选条目
public struct DesktopCandidateItem: Identifiable, Hashable, Sendable {
    public var id: String { fileName }
    public let fileName: String
    public let url: URL
    public let isDirectory: Bool
    public let isStashed: Bool
    public let groupID: UUID?
    public let isWhitelisted: Bool
    public let modifiedAt: Date

    public init(
        fileName: String,
        url: URL,
        isDirectory: Bool,
        isStashed: Bool,
        groupID: UUID?,
        isWhitelisted: Bool,
        modifiedAt: Date
    ) {
        self.fileName = fileName
        self.url = url
        self.isDirectory = isDirectory
        self.isStashed = isStashed
        self.groupID = groupID
        self.isWhitelisted = isWhitelisted
        self.modifiedAt = modifiedAt
    }
}

/// 拖入/添加收纳操作结果汇总，用于向用户展示清晰反馈
public struct StashOperationResult: Equatable, Sendable {
    public var newlyStashedCount: Int
    public var updatedGroupCount: Int
    public var rejectedNonDesktopCount: Int
    public var ignoredSystemOrMissingCount: Int

    public init(
        newlyStashedCount: Int = 0,
        updatedGroupCount: Int = 0,
        rejectedNonDesktopCount: Int = 0,
        ignoredSystemOrMissingCount: Int = 0
    ) {
        self.newlyStashedCount = newlyStashedCount
        self.updatedGroupCount = updatedGroupCount
        self.rejectedNonDesktopCount = rejectedNonDesktopCount
        self.ignoredSystemOrMissingCount = ignoredSystemOrMissingCount
    }

    public var totalAcceptedCount: Int {
        newlyStashedCount + updatedGroupCount
    }
}
