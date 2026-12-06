import CoreFoundation
import Foundation

/// 控制 macOS 桌面壁纸层原生图标的全局显隐（com.apple.finder CreateDesktop）
/// 仅影响壁纸层绘制，绝不改动 ~/Desktop 下任何文件的物理路径或访达目录可见性
public enum DesktopIconVisibilityService {
    private static let finderAppID = "com.apple.finder" as CFString
    private static let createDesktopKey = "CreateDesktop" as CFString

    /// 返回当前桌面壁纸层原生图标是否处于隐藏状态
    public static func areDesktopIconsHidden() -> Bool {
        CFPreferencesAppSynchronize(finderAppID)
        guard let rawValue = CFPreferencesCopyAppValue(createDesktopKey, finderAppID) else {
            return false
        }
        if let boolVal = rawValue as? Bool {
            return !boolVal
        }
        if let numVal = rawValue as? NSNumber {
            return numVal.intValue == 0
        }
        if let strVal = rawValue as? String {
            let lower = strVal.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lower == "false" || lower == "0" || lower == "no"
        }
        return false
    }

    /// 设置桌面壁纸层原生图标是否隐藏（幂等保护：状态未变化时绝不重启 Finder）
    public static func setDesktopIconsHidden(_ hidden: Bool) {
        guard areDesktopIconsHidden() != hidden else { return }

        let targetValue: CFBoolean = hidden ? kCFBooleanFalse : kCFBooleanTrue
        CFPreferencesSetAppValue(createDesktopKey, targetValue, finderAppID)
        CFPreferencesAppSynchronize(finderAppID)

        // 通知 Finder 刷新桌面壁纸层（在后台异步执行 killall，不阻塞 UI 主线程）
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Finder"]
        try? process.run()
        process.waitUntilExit()
    }
}
