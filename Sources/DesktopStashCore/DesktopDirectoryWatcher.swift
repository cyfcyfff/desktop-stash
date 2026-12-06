import Darwin
import Foundation

/// 监控 ~/Desktop 目录变更并防抖触发回调，用于自愈同步与可选自动收纳
public final class DesktopDirectoryWatcher {
    private let directoryURL: URL
    private let queue = DispatchQueue(label: "com.zjj.desktopstash.watcher", qos: .utility)
    private var fileDescriptor: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private var pendingWorkItem: DispatchWorkItem?
    private let debounceInterval: TimeInterval
    private let onChange: () -> Void

    public init(
        directoryURL: URL,
        debounceInterval: TimeInterval = 0.35,
        onChange: @escaping () -> Void
    ) {
        self.directoryURL = directoryURL
        self.debounceInterval = debounceInterval
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    public func start() {
        stop()

        let fd = Darwin.open(directoryURL.path, O_EVTONLY)
        guard fd >= 0 else {
            return
        }
        fileDescriptor = fd

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend],
            queue: queue
        )

        dispatchSource.setEventHandler { [weak self] in
            self?.scheduleCallback()
        }

        dispatchSource.setCancelHandler { [fd] in
            Darwin.close(fd)
        }

        source = dispatchSource
        dispatchSource.resume()
    }

    public func stop() {
        pendingWorkItem?.cancel()
        pendingWorkItem = nil

        if let source {
            source.cancel()
            self.source = nil
            self.fileDescriptor = -1
        } else if fileDescriptor >= 0 {
            Darwin.close(fileDescriptor)
            fileDescriptor = -1
        }
    }

    private func scheduleCallback() {
        pendingWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                self.onChange()
            }
        }
        pendingWorkItem = workItem
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
    }
}
