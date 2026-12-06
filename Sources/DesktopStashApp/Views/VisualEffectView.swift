import AppKit
import DesktopStashCore
import SwiftUI
import UniformTypeIdentifiers

/// 原生 macOS 毛玻璃效果背景封装（内置硬件图层连续圆角裁剪）
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active
    var cornerRadius: CGFloat = 18

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        if nsView.state != state {
            nsView.state = state
        }
        if !nsView.wantsLayer {
            nsView.wantsLayer = true
        }
        if let layer = nsView.layer {
            if layer.cornerRadius != cornerRadius {
                layer.cornerRadius = cornerRadius
            }
            if layer.cornerCurve != .continuous {
                layer.cornerCurve = .continuous
            }
            if !layer.masksToBounds {
                layer.masksToBounds = true
            }
        }
    }
}

/// 纯 AppKit 事件处理的拖拽移动/单击/双击识别视图：移动距离 < 4pt 触发点击，>= 4pt 平移窗口
struct WindowDragClickArea: NSViewRepresentable {
    var onTap: (() -> Void)?
    var onDoubleClick: (() -> Void)? = nil
    var onDragEnded: (() -> Void)?

    func makeNSView(context: Context) -> DragClickNSView {
        let view = DragClickNSView()
        view.onTap = onTap
        view.onDoubleClick = onDoubleClick
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ nsView: DragClickNSView, context: Context) {
        nsView.onTap = onTap
        nsView.onDoubleClick = onDoubleClick
        nsView.onDragEnded = onDragEnded
    }

    final class DragClickNSView: NSView {
        var onTap: (() -> Void)?
        var onDoubleClick: (() -> Void)?
        var onDragEnded: (() -> Void)?

        private var initialMouseLocation: NSPoint = .zero
        private var initialWindowOrigin: NSPoint = .zero
        private var didDrag = false

        override var mouseDownCanMoveWindow: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            initialMouseLocation = NSEvent.mouseLocation
            initialWindowOrigin = window.frame.origin
            didDrag = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let current = NSEvent.mouseLocation
            let dx = current.x - initialMouseLocation.x
            let dy = current.y - initialMouseLocation.y
            if !didDrag && hypot(dx, dy) < 4 {
                return
            }
            didDrag = true
            let nextOrigin = NSPoint(
                x: initialWindowOrigin.x + dx,
                y: initialWindowOrigin.y + dy
            )
            window.setFrameOrigin(nextOrigin)
        }

        override func mouseUp(with event: NSEvent) {
            if didDrag {
                onDragEnded?()
            } else if event.clickCount == 2, let onDoubleClick {
                onDoubleClick()
            } else if event.clickCount == 1 {
                onTap?()
            }
        }
    }
}

/// 从 SwiftUI .onDrop([.fileURL]) 异步批量提取全部文件 URL
enum FileDropExtractor {
    static func extractFileURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else {
            Task { @MainActor in completion([]) }
            return
        }

        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let parsedURL: URL?
                if let data = item as? Data {
                    parsedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    parsedURL = url
                } else if let nsURL = item as? NSURL {
                    parsedURL = nsURL as URL
                } else if let str = item as? String {
                    parsedURL = URL(string: str)
                } else {
                    parsedURL = nil
                }

                if let parsedURL {
                    lock.lock()
                    urls.append(parsedURL)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            Task { @MainActor in
                completion(urls)
            }
        }
    }
}

/// 展开面板四边 + 四角（共 8 方向）自由拖动调整大小透明覆盖层
struct WindowEdgeResizeOverlay: NSViewRepresentable {
    var minSize: NSSize = NSSize(width: 340, height: 240)
    var onResizeEnded: ((NSSize) -> Void)?

    func makeNSView(context: Context) -> EdgeResizeNSView {
        let view = EdgeResizeNSView()
        view.minSize = minSize
        view.onResizeEnded = onResizeEnded
        return view
    }

    func updateNSView(_ nsView: EdgeResizeNSView, context: Context) {
        nsView.minSize = minSize
        nsView.onResizeEnded = onResizeEnded
    }

    final class EdgeResizeNSView: NSView {
        enum ResizeZone {
            case left, right, top, bottom
            case topLeft, topRight, bottomLeft, bottomRight
        }

        var minSize: NSSize = NSSize(width: 340, height: 240)
        var onResizeEnded: ((NSSize) -> Void)?

        private let edgeInset: CGFloat = 6
        private let cornerSize: CGFloat = 14
        private let bottomRightGripSize: CGFloat = 20

        private var trackingAreaRef: NSTrackingArea?
        private var activeZone: ResizeZone?
        private var startMouseLocation: NSPoint = .zero
        private var startWindowFrame: NSRect = .zero
        private var didResize = false

        override var mouseDownCanMoveWindow: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingAreaRef {
                removeTrackingArea(existing)
            }
            let options: NSTrackingArea.Options = [
                .mouseMoved,
                .mouseEnteredAndExited,
                .activeAlways,
                .inVisibleRect
            ]
            let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingAreaRef = area
        }

        /// 仅在四边及四角缩放热区响应命中测试，其余中心区域直接穿透给下层 SwiftUI 控件与拖放区
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard !isHidden, alphaValue > 0.01 else { return nil }
            let local = convert(point, from: superview)
            guard bounds.contains(local), resizeZone(at: local) != nil else {
                return nil
            }
            return self
        }

        override func mouseMoved(with event: NSEvent) {
            guard activeZone == nil else { return }
            let local = convert(event.locationInWindow, from: nil)
            if let zone = resizeZone(at: local) {
                cursor(for: zone).set()
            } else {
                NSCursor.arrow.set()
            }
        }

        override func mouseExited(with event: NSEvent) {
            if activeZone == nil {
                NSCursor.arrow.set()
            }
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            let local = convert(event.locationInWindow, from: nil)
            guard let zone = resizeZone(at: local) else { return }
            activeZone = zone
            startMouseLocation = NSEvent.mouseLocation
            startWindowFrame = window.frame
            didResize = false
            cursor(for: zone).set()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window, let zone = activeZone else { return }
            let currentMouse = NSEvent.mouseLocation
            let dx = currentMouse.x - startMouseLocation.x
            let dy = currentMouse.y - startMouseLocation.y

            let screens = NSScreen.screens
            let matchedScreen: NSScreen?
            if let idx = ScreenGeometry.bestScreenIndex(for: startWindowFrame, in: screens.map(\.frame)) {
                matchedScreen = screens[idx]
            } else {
                matchedScreen = window.screen ?? screens.first
            }
            let visible = matchedScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let boundRect = visible.insetBy(dx: 6, dy: 6)

            var newX = startWindowFrame.minX
            var newY = startWindowFrame.minY
            var newW = startWindowFrame.width
            var newH = startWindowFrame.height

            switch zone {
            case .left, .topLeft, .bottomLeft:
                let clampedX = min(max(startWindowFrame.minX + dx, boundRect.minX), startWindowFrame.maxX - minSize.width)
                newX = clampedX
                newW = startWindowFrame.maxX - clampedX
            case .right, .topRight, .bottomRight:
                let maxAllowedW = max(minSize.width, boundRect.maxX - startWindowFrame.minX)
                newW = min(max(startWindowFrame.width + dx, minSize.width), maxAllowedW)
            case .top, .bottom:
                break
            }

            switch zone {
            case .bottom, .bottomLeft, .bottomRight:
                let clampedY = min(max(startWindowFrame.minY + dy, boundRect.minY), startWindowFrame.maxY - minSize.height)
                newY = clampedY
                newH = startWindowFrame.maxY - clampedY
            case .top, .topLeft, .topRight:
                let maxAllowedH = max(minSize.height, boundRect.maxY - startWindowFrame.minY)
                newH = min(max(startWindowFrame.height + dy, minSize.height), maxAllowedH)
            case .left, .right:
                break
            }

            let targetFrame = NSRect(x: newX, y: newY, width: newW, height: newH)
            if targetFrame != window.frame {
                didResize = true
                window.setFrame(targetFrame, display: true, animate: false)
            }
            cursor(for: zone).set()
        }

        override func mouseUp(with event: NSEvent) {
            defer {
                activeZone = nil
                let local = convert(event.locationInWindow, from: nil)
                if let zone = resizeZone(at: local) {
                    cursor(for: zone).set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            if didResize, let window {
                onResizeEnded?(window.frame.size)
            }
        }

        /// 判断局部坐标所处的缩放热区（默认 AppKit 左下角坐标系）
        private func resizeZone(at local: NSPoint) -> ResizeZone? {
            let nearLeft = local.x <= edgeInset
            let nearRight = bounds.width - local.x <= edgeInset
            let nearBottom = local.y <= edgeInset
            let nearTop = bounds.height - local.y <= edgeInset

            let cornerLeft = local.x <= cornerSize
            let cornerRight = bounds.width - local.x <= cornerSize
            let cornerBottom = local.y <= cornerSize
            let cornerTop = bounds.height - local.y <= cornerSize

            // 右下角扩大到 20x20pt，方便直接抓握斜纹手柄
            if bounds.width - local.x <= bottomRightGripSize && local.y <= bottomRightGripSize {
                return .bottomRight
            }
            if cornerLeft && cornerBottom { return .bottomLeft }
            if cornerLeft && cornerTop { return .topLeft }
            if cornerRight && cornerTop { return .topRight }

            if nearLeft { return .left }
            if nearRight { return .right }
            if nearBottom { return .bottom }
            if nearTop { return .top }
            return nil
        }

        private func cursor(for zone: ResizeZone) -> NSCursor {
            if #available(macOS 15.0, *) {
                switch zone {
                case .left: return .frameResize(position: .left, directions: .all)
                case .right: return .frameResize(position: .right, directions: .all)
                case .top: return .frameResize(position: .top, directions: .all)
                case .bottom: return .frameResize(position: .bottom, directions: .all)
                case .topLeft: return .frameResize(position: .topLeft, directions: .all)
                case .topRight: return .frameResize(position: .topRight, directions: .all)
                case .bottomLeft: return .frameResize(position: .bottomLeft, directions: .all)
                case .bottomRight: return .frameResize(position: .bottomRight, directions: .all)
                }
            } else {
                switch zone {
                case .left, .right: return .resizeLeftRight
                case .top, .bottom: return .resizeUpDown
                default: return .crosshair
                }
            }
        }
    }
}
