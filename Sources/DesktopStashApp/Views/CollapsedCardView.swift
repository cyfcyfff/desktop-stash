import AppKit
import DesktopStashCore
import SwiftUI

/// 折叠态桌面毛玻璃小卡片：可自由拖动摆放、点击展开面板、拖入桌面文件即松手收纳
struct CollapsedCardView: View {
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    @State private var isDropTargeted = false

    var body: some View {
        let accent = controller.cardDescriptor.accentTheme.swiftUIColor
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    isDropTargeted
                        ? accent.opacity(0.95)
                        : Color.white.opacity(0.24),
                    lineWidth: isDropTargeted ? 2 : 1
                )

            // 全卡片无冲突 AppKit 拖拽/点击底板
            WindowDragClickArea(
                onTap: {
                    controller.expand(summonFloating: false)
                },
                onDragEnded: {
                    controller.persistCurrentDragOrigin()
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            HStack(spacing: 12) {
                iconStackView(accent: accent)
                titleColumn
                Spacer(minLength: 4)
                trailingBadge
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .allowsHitTesting(false)
        }
        .frame(width: 246, height: 74)
        .scaleEffect(isDropTargeted ? 1.03 : 1.0)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            FileDropExtractor.extractFileURLs(from: providers) { urls in
                guard !urls.isEmpty else { return }
                let result = store.stash(urls: urls)
                if result.rejectedNonDesktopCount > 0 && !controller.isExpanded {
                    // 拖入非所属目录文件时弹出面板显示友好 Toast 提示
                    controller.expand(summonFloating: true)
                }
            }
            return true
        }
        .contextMenu {
            Button("展开面板") {
                controller.expand(summonFloating: true)
            }
            Button("新建自定义路径卡片...") {
                controller.coordinator?.openCreateCardWindow()
            }
            Divider()
            Button("卡片设置...") {
                controller.summonSettings()
            }
            Button("重置卡片位置") {
                controller.resetPositionToDefault()
            }
            if controller.cardDescriptor.mode == .directoryMirror {
                Divider()
                Button("从桌面移除此卡片", role: .destructive) {
                    controller.coordinator?.removeCard(id: controller.cardDescriptor.id)
                }
            }
        }
    }

    @ViewBuilder
    private func iconStackView(accent: Color) -> some View {
        let previewURLs = store.topPreviewURLs(limit: 3)
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(0.14))
                .frame(width: 46, height: 46)

            if isDropTargeted {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(accent)
            } else if previewURLs.isEmpty {
                Image(systemName: controller.cardDescriptor.iconName)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(accent)
            } else {
                ForEach(Array(previewURLs.enumerated().reversed()), id: \.offset) { index, url in
                    Image(nsImage: SystemIconLoader.icon(for: url, size: 32))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 28, height: 28)
                        .offset(
                            x: CGFloat(index - 1) * 5,
                            y: CGFloat(index - 1) * 3
                        )
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                }
            }
        }
    }

    private var titleColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(isDropTargeted ? "松手即可处理" : controller.cardDescriptor.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(subtitleText)
                .font(.system(size: 11))
                .foregroundStyle(store.isTemporaryReveal ? Color.orange : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var trailingBadge: some View {
        HStack(spacing: 4) {
            Text("\(store.items.count)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.1)))

            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
        }
    }

    private var subtitleText: String {
        if controller.cardDescriptor.mode == .directoryMirror {
            return "\(controller.cardDescriptor.abbreviatedPath) · 点击展开"
        }
        if isDropTargeted {
            return "原路径保持 ~/Desktop 不变"
        }
        if store.isTemporaryReveal {
            return "壁纸图标已显示 · 点击展开"
        }
        if store.items.isEmpty {
            return "访达原样可见 · 点击展开"
        }
        return "访达原样可见 · 点击展开"
    }
}
