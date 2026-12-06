import AppKit
import Quartz

/// 协调 macOS 原生 QuickLook 面板（选中项按 Space 实时预览）
@MainActor
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookCoordinator()

    private var previewURL: URL?

    var isPanelVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func togglePreview(for url: URL?) {
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            return
        }

        guard let panel = QLPreviewPanel.shared() else {
            return
        }

        if panel.isVisible && previewURL?.path == url.path {
            panel.orderOut(nil)
            return
        }

        previewURL = url
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()

        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func updateSelectionIfVisible(_ url: URL?) {
        guard isPanelVisible, let url, FileManager.default.fileExists(atPath: url.path) else {
            return
        }
        previewURL = url
        QLPreviewPanel.shared().reloadData()
    }

    func closeIfVisible() {
        if isPanelVisible {
            QLPreviewPanel.shared().orderOut(nil)
        }
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            previewURL != nil ? 1 : 0
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        MainActor.assumeIsolated {
            previewURL as NSURL?
        }
    }
}
