import Darwin
import Foundation

public enum StashValidationError: Error, Equatable {
    case fileDoesNotExist
    case notInDesktopRoot
    case systemOrTransientItem
}

/// 负责 macOS 原生 UF_HIDDEN 标志位读写与桌面顶层路径校验
public enum FileVisibilityService {
    /// 常见浏览器下载中的临时扩展名，防止自动收纳中断下载
    private static let transientExtensions: Set<String> = [
        "download", "crdownload", "part", "tmp", "partial"
    ]

    /// 精确检测文件的 BSD UF_HIDDEN 标志位
    public static func isFileHidden(_ url: URL) -> Bool {
        var st = stat()
        guard Darwin.lstat(url.path, &st) == 0 else {
            return false
        }
        return (st.st_flags & UInt32(UF_HIDDEN)) != 0
    }

    /// 设置或清除 UF_HIDDEN，优先使用 URLResourceValues 通知 Finder 刷新桌面图标
    public static func setFileHidden(_ hidden: Bool, at url: URL) throws {
        var mutableURL = url
        var resourceValues = URLResourceValues()
        resourceValues.isHidden = hidden
        try mutableURL.setResourceValues(resourceValues)

        // 若文件系统/symlink 导致 URLResourceValues 未同步到位，用 chflags 兜底
        if isFileHidden(url) != hidden {
            var st = stat()
            if Darwin.lstat(url.path, &st) == 0 {
                let newFlags: UInt32 = hidden
                    ? (st.st_flags | UInt32(UF_HIDDEN))
                    : (st.st_flags & ~UInt32(UF_HIDDEN))
                let rc = Darwin.chflags(url.path, newFlags)
                if rc != 0 {
                    throw NSError(
                        domain: NSPOSIXErrorDomain,
                        code: Int(errno),
                        userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(errno))]
                    )
                }
            }
        }
    }

    /// 校验条目是否严格属于桌面顶层目录且非系统/临时文件
    public static func validateDesktopItem(_ url: URL, desktopURL: URL) -> Result<URL, StashValidationError> {
        let standardizedDesktop = desktopURL.resolvingSymlinksInPath().standardizedFileURL
        let standardizedItem = url.resolvingSymlinksInPath().standardizedFileURL

        guard FileManager.default.fileExists(atPath: standardizedItem.path) else {
            return .failure(.fileDoesNotExist)
        }

        let parentURL = standardizedItem.deletingLastPathComponent().standardizedFileURL
        guard parentURL.path == standardizedDesktop.path else {
            return .failure(.notInDesktopRoot)
        }

        let name = standardizedItem.lastPathComponent
        if isIgnoredFileName(name, url: standardizedItem) {
            return .failure(.systemOrTransientItem)
        }

        return .success(standardizedItem)
    }

    public static func isIgnoredFileName(_ name: String, url: URL) -> Bool {
        if name.isEmpty || name.hasPrefix(".") || name.hasPrefix("~$") || name == "Icon\r" {
            return true
        }
        let ext = url.pathExtension.lowercased()
        if transientExtensions.contains(ext) {
            return true
        }
        return false
    }

    /// 判断路径是否为目录（不把 .app 包当作需要内部钻取的普通文件夹）
    public static func isBrowsableDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        let ext = url.pathExtension.lowercased()
        // .app / .bundle 等 macOS 包在桌面习惯上作为整体打开，不当普通目录钻取
        if ext == "app" || ext == "framework" || ext == "bundle" {
            return false
        }
        return true
    }

    public static func isAnyDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return false
        }
        return isDir.boolValue
    }
}
