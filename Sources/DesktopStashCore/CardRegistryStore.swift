import Foundation

public enum CardRegistryError: Error, Equatable {
    case directoryDoesNotExist
    case duplicateDirectory(StashCardDescriptor)
}

/// 管理多张桌面收纳卡片的注册表（cards.json），并无缝兼容既有单卡 state.json
@MainActor
public final class CardRegistryStore: ObservableObject {
    @Published public private(set) var cards: [StashCardDescriptor]

    public let baseDirectoryURL: URL
    public let registryFileURL: URL
    public let desktopDirectoryURL: URL

    public init(
        baseDirectoryURL: URL = DesktopStashStore.defaultStateFileURL().deletingLastPathComponent(),
        desktopDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    ) {
        self.baseDirectoryURL = baseDirectoryURL.standardizedFileURL
        self.registryFileURL = self.baseDirectoryURL.appendingPathComponent("cards.json", isDirectory: false)
        self.desktopDirectoryURL = desktopDirectoryURL.resolvingSymlinksInPath().standardizedFileURL

        let loaded = Self.loadCards(from: self.registryFileURL)
        if loaded.isEmpty {
            // 首次迁移或首次启动：将原 state.json 直接注册为内置「桌面收纳」主卡，零丢失继承原有数据
            let defaultDesktopCard = StashCardDescriptor(
                id: StashCardDescriptor.defaultDesktopCardID,
                title: "桌面收纳",
                directoryPath: self.desktopDirectoryURL.path,
                mode: .desktopCurated,
                accentTheme: .blue,
                iconName: "archivebox.fill",
                stateFileName: "state.json"
            )
            self.cards = [defaultDesktopCard]
            saveRegistry()
        } else {
            self.cards = loaded
        }
    }

    public func stateFileURL(for card: StashCardDescriptor) -> URL {
        baseDirectoryURL.appendingPathComponent(card.stateFileName, isDirectory: false)
    }

    @discardableResult
    public func addDirectoryCard(
        directoryURL: URL,
        title: String,
        accentTheme: CardAccentTheme = .indigo,
        iconName: String = "folder.fill"
    ) -> Result<StashCardDescriptor, CardRegistryError> {
        let standardized = directoryURL.resolvingSymlinksInPath().standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.directoryDoesNotExist)
        }

        if let existing = cards.first(where: {
            URL(fileURLWithPath: $0.directoryPath).resolvingSymlinksInPath().standardizedFileURL.path == standardized.path
        }) {
            return .failure(.duplicateDirectory(existing))
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? standardized.lastPathComponent : trimmedTitle

        let id = UUID()
        let descriptor = StashCardDescriptor(
            id: id,
            title: finalTitle,
            directoryPath: standardized.path,
            mode: .directoryMirror,
            accentTheme: accentTheme,
            iconName: iconName,
            stateFileName: "card-\(id.uuidString).json"
        )
        cards.append(descriptor)
        saveRegistry()
        return .success(descriptor)
    }

    public func updateCard(_ updated: StashCardDescriptor) {
        guard let idx = cards.firstIndex(where: { $0.id == updated.id }) else { return }
        cards[idx] = updated
        saveRegistry()
    }

    /// 移除自定义目录卡片（仅移除卡片视图配置与元数据文件，绝不删除磁盘原目录文件）
    @discardableResult
    public func removeCard(id: UUID) -> Bool {
        guard let idx = cards.firstIndex(where: { $0.id == id }) else { return false }
        let removed = cards[idx]
        guard removed.mode != .desktopCurated else { return false }

        cards.remove(at: idx)
        saveRegistry()

        let stateURL = stateFileURL(for: removed)
        try? FileManager.default.removeItem(at: stateURL)
        return true
    }

    private func saveRegistry() {
        do {
            try FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(cards)
            try data.write(to: registryFileURL, options: .atomic)
        } catch {
            // 持久化失败不崩溃主线程
        }
    }

    private static func loadCards(from url: URL) -> [StashCardDescriptor] {
        guard let data = try? Data(contentsOf: url) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([StashCardDescriptor].self, from: data)) ?? []
    }
}
