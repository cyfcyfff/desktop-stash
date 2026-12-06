import Foundation

/// 管理每张卡片背面名片自定义图片（头像与背景图）的安全拷贝存储与清理
public struct BackCardAssetManager: Sendable {
    public let assetsDirectoryURL: URL

    public init(baseDirectoryURL: URL) {
        self.assetsDirectoryURL = baseDirectoryURL
            .standardizedFileURL
            .appendingPathComponent("assets", isDirectory: true)
    }

    /// 将用户选取的本地图片拷贝至应用数据目录，防止原文件移动或删除后名片图片失效
    public func importImage(
        from sourceURL: URL,
        prefix: String,
        replacing oldFileName: String? = nil
    ) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: assetsDirectoryURL, withIntermediateDirectories: true)

        let ext = sourceURL.pathExtension.isEmpty ? "png" : sourceURL.pathExtension.lowercased()
        let fileName = "\(prefix)-\(UUID().uuidString).\(ext)"
        let destinationURL = assetsDirectoryURL.appendingPathComponent(fileName, isDirectory: false)

        try fm.copyItem(at: sourceURL, to: destinationURL)

        if let oldFileName, oldFileName != fileName {
            removeAsset(fileName: oldFileName)
        }
        return fileName
    }

    public func resolveAssetURL(fileName: String?) -> URL? {
        guard let fileName, !fileName.isEmpty else { return nil }
        let url = assetsDirectoryURL.appendingPathComponent(fileName, isDirectory: false)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func removeAsset(fileName: String?) {
        guard let fileName, !fileName.isEmpty else { return }
        let url = assetsDirectoryURL.appendingPathComponent(fileName, isDirectory: false)
        try? FileManager.default.removeItem(at: url)
    }
}
