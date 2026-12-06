import CoreGraphics
import Foundation

/// 纯几何多显示器屏幕归属与边界钳制工具（可独立进行无 GUI 单元测试）
public enum ScreenGeometry {
    /// 根据窗口矩形精确判定所属显示器索引：
    /// 1) 优先匹配包含窗口中心点的屏幕；
    /// 2) 其次匹配交集面积最大的屏幕；
    /// 3) 均不相交时返回 nil，由调用方回退到主显示器（screens.first）。
    public static func bestScreenIndex(for rect: CGRect, in screenFrames: [CGRect]) -> Int? {
        guard !screenFrames.isEmpty else { return nil }

        let center = CGPoint(x: rect.midX, y: rect.midY)
        if let centerMatch = screenFrames.firstIndex(where: { $0.contains(center) }) {
            return centerMatch
        }

        var bestIndex: Int?
        var bestArea: CGFloat = 0

        for (idx, frame) in screenFrames.enumerated() {
            let intersection = rect.intersection(frame)
            guard !intersection.isNull, !intersection.isEmpty else { continue }
            let area = intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                bestIndex = idx
            }
        }
        return bestIndex
    }

    public static func clampOrigin(
        _ origin: CGPoint,
        size: CGSize,
        in visibleFrame: CGRect,
        padding: CGFloat = 10
    ) -> CGPoint {
        let minX = visibleFrame.minX + padding
        let maxX = max(minX, visibleFrame.maxX - size.width - padding)
        let minY = visibleFrame.minY + padding
        let maxY = max(minY, visibleFrame.maxY - size.height - padding)

        return CGPoint(
            x: min(max(origin.x, minX), maxX),
            y: min(max(origin.y, minY), maxY)
        )
    }

    public static func expandedFrame(
        fromCollapsedRect collapsedRect: CGRect,
        expandedSize: CGSize,
        in visibleFrame: CGRect,
        padding: CGFloat = 10
    ) -> CGRect {
        let isOnRightHalf = collapsedRect.midX >= visibleFrame.midX
        let desiredX = isOnRightHalf ? (collapsedRect.maxX - expandedSize.width) : collapsedRect.minX
        let desiredY = collapsedRect.maxY - expandedSize.height

        let clampedOrigin = clampOrigin(
            CGPoint(x: desiredX, y: desiredY),
            size: expandedSize,
            in: visibleFrame,
            padding: padding
        )
        return CGRect(origin: clampedOrigin, size: expandedSize)
    }
}
