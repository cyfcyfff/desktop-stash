import AppKit
import SwiftUI

/// 记录纵向 ScrollView 滚动状态并隐藏原生常驻滚动条轨道
@MainActor
final class ScrollIndicatorState: ObservableObject {
    @Published var isVisible: Bool = false
    @Published var progress: CGFloat = 0
    @Published var visibleRatio: CGFloat = 1
    @Published var canScroll: Bool = false
}

/// 挂载在 ScrollView 内容背后，禁用系统遗留滚动槽并仅在真实滚动时驱动胶囊指示条显示
/// 注意：此处绝不使用 @ObservedObject 持有 state，避免写入 @Published 后反向触发 updateNSView 死循环
struct VerticalScrollObserver: NSViewRepresentable {
    let state: ScrollIndicatorState

    func makeNSView(context: Context) -> ObserverNSView {
        let view = ObserverNSView()
        view.state = state
        return view
    }

    func updateNSView(_ nsView: ObserverNSView, context: Context) {
        nsView.state = state
        if !nsView.isAttached {
            DispatchQueue.main.async { [weak nsView] in
                nsView?.attachToEnclosingScrollViewIfNeeded()
            }
        }
    }

    final class ObserverNSView: NSView {
        weak var state: ScrollIndicatorState?
        private weak var observedScrollView: NSScrollView?
        private var boundsObserver: NSObjectProtocol?
        private var frameObserver: NSObjectProtocol?
        private var hideWorkItem: DispatchWorkItem?
        private var lastOffsetY: CGFloat?
        private var lastViewportHeight: CGFloat?

        var isAttached: Bool {
            observedScrollView != nil
        }

        deinit {
            detach()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            DispatchQueue.main.async { [weak self] in
                self?.attachToEnclosingScrollViewIfNeeded()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                detach()
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.attachToEnclosingScrollViewIfNeeded()
                }
            }
        }

        func attachToEnclosingScrollViewIfNeeded() {
            guard let scrollView = findEnclosingScrollView() else { return }
            guard observedScrollView !== scrollView else { return }

            detach()
            observedScrollView = scrollView

            // 仅在首次挂载到新 NSScrollView 时禁用系统常驻滚动槽
            if scrollView.hasVerticalScroller {
                scrollView.hasVerticalScroller = false
            }
            if scrollView.hasHorizontalScroller {
                scrollView.hasHorizontalScroller = false
            }
            scrollView.autohidesScrollers = true

            let clipView = scrollView.contentView
            clipView.postsBoundsChangedNotifications = true
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: clipView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.syncMetrics(triggerVisibility: true)
                }
            }

            if let docView = scrollView.documentView {
                docView.postsFrameChangedNotifications = true
                frameObserver = NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification,
                    object: docView,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        self?.syncMetrics(triggerVisibility: false)
                    }
                }
            }

            syncMetrics(triggerVisibility: false)
        }

        private func syncMetrics(triggerVisibility: Bool) {
            guard let scrollView = observedScrollView,
                  let docView = scrollView.documentView,
                  let state else { return }

            let clipView = scrollView.contentView
            let clipBounds = clipView.bounds
            let docRect = docView.frame

            let maxScrollY = max(0, docRect.height - clipBounds.height)
            let canScroll = maxScrollY > 2
            let rawOffsetY = clipView.isFlipped
                ? (clipBounds.origin.y - docRect.minY)
                : (docRect.maxY - clipBounds.maxY)
            let clampedOffset = min(max(rawOffsetY, 0), maxScrollY)

            let progress = maxScrollY > 0 ? (clampedOffset / maxScrollY) : 0
            let ratio = docRect.height > 0 ? min(1, clipBounds.height / docRect.height) : 1

            let previousOffset = lastOffsetY
            let previousViewportH = lastViewportHeight
            lastOffsetY = clampedOffset
            lastViewportHeight = clipBounds.height

            // 仅当数值真实发生变化时才写回 @Published，避免无意义 UI 重绘
            if state.canScroll != canScroll {
                state.canScroll = canScroll
            }
            if abs(state.progress - progress) > 0.002 {
                state.progress = progress
            }
            if abs(state.visibleRatio - ratio) > 0.002 {
                state.visibleRatio = ratio
            }

            if !canScroll {
                hideWorkItem?.cancel()
                if state.isVisible {
                    state.isVisible = false
                }
                return
            }

            let isResizingViewport = previousViewportH.map { abs(clipBounds.height - $0) > 0.8 } ?? false
            let didScrollMove = previousOffset.map { abs(clampedOffset - $0) > 0.8 } ?? false

            if triggerVisibility && didScrollMove && !isResizingViewport {
                if !state.isVisible {
                    state.isVisible = true
                }
                scheduleHide()
            }
        }

        private func scheduleHide() {
            hideWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    self?.state?.isVisible = false
                }
            }
            hideWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: item)
        }

        private func findEnclosingScrollView() -> NSScrollView? {
            var current: NSView? = superview
            while let node = current {
                if let sv = node as? NSScrollView {
                    return sv
                }
                current = node.superview
            }
            return nil
        }

        private func detach() {
            hideWorkItem?.cancel()
            hideWorkItem = nil
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
                self.boundsObserver = nil
            }
            if let frameObserver {
                NotificationCenter.default.removeObserver(frameObserver)
                self.frameObserver = nil
            }
            observedScrollView = nil
            lastOffsetY = nil
            lastViewportHeight = nil
        }
    }
}

/// 自带“静止完全隐藏、滑动时浮现纤细指示条”的纵向滚动容器
struct AutoHidingVerticalScrollView<Content: View>: View {
    @StateObject private var state = ScrollIndicatorState()
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content()
                .background(VerticalScrollObserver(state: state))
        }
        .overlay(alignment: .trailing) {
            GeometryReader { proxy in
                if state.canScroll {
                    let trackHeight = max(20, proxy.size.height - 12)
                    let thumbHeight = min(trackHeight, max(28, trackHeight * state.visibleRatio))
                    let travel = max(0, trackHeight - thumbHeight)
                    let yOffset = 6 + travel * state.progress

                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.32))
                        .frame(width: 4.5, height: thumbHeight)
                        .offset(x: proxy.size.width - 7.5, y: yOffset)
                        .opacity(state.isVisible ? 1 : 0)
                        .animation(.easeOut(duration: state.isVisible ? 0.12 : 0.32), value: state.isVisible)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// 分类栏横向滚轮桥接器：在鼠标悬停分类区域时将滚轮纵向滚动映射为顺滑横向移动
struct HorizontalWheelScrollBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> WheelBridgeNSView {
        WheelBridgeNSView()
    }

    func updateNSView(_ nsView: WheelBridgeNSView, context: Context) {
        if !nsView.isReady {
            DispatchQueue.main.async { [weak nsView] in
                nsView?.installIfNeeded()
            }
        }
    }

    final class WheelBridgeNSView: NSView {
        private var wheelMonitor: Any?
        private weak var configuredScrollView: NSScrollView?

        var isReady: Bool {
            wheelMonitor != nil && configuredScrollView != nil
        }

        deinit {
            removeMonitor()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                removeMonitor()
                configuredScrollView = nil
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.installIfNeeded()
                }
            }
        }

        func installIfNeeded() {
            if let sv = findEnclosingScrollView(), configuredScrollView !== sv {
                configuredScrollView = sv
                if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
                if sv.hasVerticalScroller { sv.hasVerticalScroller = false }
            }
            guard wheelMonitor == nil, window != nil else { return }

            wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self,
                      let scrollView = self.configuredScrollView ?? self.findEnclosingScrollView(),
                      let hostWindow = scrollView.window,
                      event.window === hostWindow else {
                    return event
                }

                let pointInScrollView = scrollView.convert(event.locationInWindow, from: nil)
                guard scrollView.bounds.contains(pointInScrollView) else {
                    return event
                }

                let absX = abs(event.scrollingDeltaX)
                let absY = abs(event.scrollingDeltaY)
                if absX > absY {
                    return event
                }

                guard absY > 0.001, let docView = scrollView.documentView else {
                    return event
                }

                let clipView = scrollView.contentView
                let clipBounds = clipView.bounds
                let docFrame = docView.frame
                let maxScrollX = max(0, docFrame.width - clipBounds.width)
                guard maxScrollX > 1 else {
                    return event
                }

                let delta: CGFloat
                if event.hasPreciseScrollingDeltas {
                    delta = -event.scrollingDeltaY
                } else {
                    let scaled = -event.scrollingDeltaY * 26
                    delta = abs(scaled) < 34 ? (scaled >= 0 ? 34 : -34) : scaled
                }

                let minX = docFrame.minX
                let nextX = min(max(clipBounds.origin.x + delta, minX), minX + maxScrollX)
                clipView.scroll(to: NSPoint(x: nextX, y: clipBounds.origin.y))
                scrollView.reflectScrolledClipView(clipView)
                return nil
            }
        }

        private func findEnclosingScrollView() -> NSScrollView? {
            var current: NSView? = superview
            while let node = current {
                if let sv = node as? NSScrollView {
                    return sv
                }
                current = node.superview
            }
            return nil
        }

        private func removeMonitor() {
            if let wheelMonitor {
                NSEvent.removeMonitor(wheelMonitor)
                self.wheelMonitor = nil
            }
        }
    }
}
