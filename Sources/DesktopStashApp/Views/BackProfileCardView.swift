import AppKit
import DesktopStashCore
import ImageIO
import SwiftUI

/// 背面名片自定义图片硬件降采样缓存：避免 4K 原图反复从磁盘解码占用数十 MB IOSurface 显存
@MainActor
enum BackCardImageCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 8
        return c
    }()

    static func image(at url: URL, maxPixelSize: Int) -> NSImage? {
        let key = "\(url.path)|\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        cache.setObject(image, forKey: key)
        return image
    }
}

extension BackCardGradientPreset {
    var gradientColors: [Color] {
        switch self {
        case .aurora:
            return [
                Color(red: 0.08, green: 0.14, blue: 0.28),
                Color(red: 0.12, green: 0.35, blue: 0.48),
                Color(red: 0.18, green: 0.56, blue: 0.58)
            ]
        case .sunset:
            return [
                Color(red: 0.35, green: 0.14, blue: 0.26),
                Color(red: 0.72, green: 0.29, blue: 0.32),
                Color(red: 0.90, green: 0.56, blue: 0.32)
            ]
        case .emerald:
            return [
                Color(red: 0.07, green: 0.20, blue: 0.19),
                Color(red: 0.12, green: 0.38, blue: 0.34),
                Color(red: 0.24, green: 0.55, blue: 0.46)
            ]
        case .indigo:
            return [
                Color(red: 0.11, green: 0.11, blue: 0.26),
                Color(red: 0.25, green: 0.21, blue: 0.52),
                Color(red: 0.44, green: 0.30, blue: 0.70)
            ]
        case .slate:
            return [
                Color(red: 0.12, green: 0.13, blue: 0.16),
                Color(red: 0.20, green: 0.22, blue: 0.26),
                Color(red: 0.29, green: 0.31, blue: 0.36)
            ]
        case .rose:
            return [
                Color(red: 0.34, green: 0.16, blue: 0.27),
                Color(red: 0.62, green: 0.30, blue: 0.46),
                Color(red: 0.85, green: 0.55, blue: 0.64)
            ]
        }
    }
}

/// 展开面板背面：可完全自定义的个人/主题名片卡片（平时 100% 纯净无按钮，悬停浮现角标，双击空白翻回正面）
struct BackProfileCardView: View {
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    @State private var isHoveringCard = false

    private var profile: BackCardProfile { store.backCardProfile }
    private var accentColor: Color { controller.cardDescriptor.accentTheme.swiftUIColor }

    private var usesLightForeground: Bool {
        profile.backgroundStyle != .frostedAccent
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let isCompact = size.width < 400 || size.height < 320

            ZStack {
                backgroundLayer(size: size)

                // 全卡片空白区域拖动移动窗口 + 双击翻回正面
                WindowDragClickArea(
                    onTap: nil,
                    onDoubleClick: {
                        store.toggleFlipSide()
                    },
                    onDragEnded: {
                        controller.persistCurrentDragOrigin()
                    }
                )

                // 主内容排版：简洁居中
                VStack(spacing: isCompact ? 10 : 14) {
                    Spacer(minLength: 4)

                    identityCenterBlock(isCompact: isCompact)

                    Spacer(minLength: 6)

                    if !profile.tags.isEmpty {
                        tagsBar
                    }
                }
                .padding(.horizontal, isCompact ? 18 : 26)
                .padding(.vertical, isCompact ? 16 : 22)
                .frame(width: size.width, height: size.height)

                // 右上角悬停浮现的极简工具按钮组（移开鼠标时完全隐藏）
                VStack {
                    HStack {
                        Spacer()
                        hoverActionToolbar
                    }
                    Spacer()
                }
                .padding(12)
                .opacity(isHoveringCard ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: isHoveringCard)

                // 外层精致高光圆角描边
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        usesLightForeground ? Color.white.opacity(0.28) : Color.white.opacity(0.24),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .frame(
            minWidth: DesktopWindowController.minExpandedSize.width,
            maxWidth: .infinity,
            minHeight: DesktopWindowController.minExpandedSize.height,
            maxHeight: .infinity
        )
        .onHover { hovering in
            isHoveringCard = hovering
        }
        .overlay {
            WindowEdgeResizeOverlay(minSize: DesktopWindowController.minExpandedSize) { newSize in
                controller.persistExpandedResize(size: newSize)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            BackCornerGripIndicator(isLight: usesLightForeground)
                .padding(7)
                .opacity(isHoveringCard ? 0.9 : 0.35)
                .animation(.easeOut(duration: 0.16), value: isHoveringCard)
                .allowsHitTesting(false)
        }
    }

    // MARK: - 背景渲染层

    @ViewBuilder
    private func backgroundLayer(size: CGSize) -> some View {
        switch profile.backgroundStyle {
        case .frostedAccent:
            ZStack {
                VisualEffectBackground(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    cornerRadius: 18
                )

                // 柔和主题光晕装饰
                RadialGradient(
                    colors: [accentColor.opacity(0.24), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: max(size.width, size.height) * 0.72
                )

                RadialGradient(
                    colors: [accentColor.opacity(0.14), .clear],
                    center: .bottomTrailing,
                    startRadius: 10,
                    endRadius: max(size.width, size.height) * 0.65
                )
            }

        case .presetGradient:
            ZStack {
                LinearGradient(
                    colors: profile.gradientPreset.gradientColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [Color.white.opacity(0.18), .clear],
                    center: .topLeading,
                    startRadius: 5,
                    endRadius: max(size.width, size.height) * 0.65
                )
            }

        case .customImage:
            ZStack {
                if let url = store.resolveBackCardAssetURL(fileName: profile.backgroundImageFileName),
                   let nsImage = BackCardImageCache.image(at: url, maxPixelSize: 1280) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                        .blur(radius: profile.backgroundBlur)
                        .scaleEffect(profile.backgroundBlur > 0 ? 1.06 : 1.0)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: profile.gradientPreset.gradientColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                Color.black.opacity(min(max(profile.backgroundDimming, 0), 0.75))
            }
        }
    }

    // MARK: - 居中名片主体（头像、标题、副标题、签名）

    private func identityCenterBlock(isCompact: Bool) -> some View {
        VStack(spacing: isCompact ? 8 : 11) {
            if profile.showAvatar {
                avatarView(diameter: isCompact ? 68 : 88)
                    .padding(.bottom, isCompact ? 2 : 4)
            }

            if !profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(profile.displayName)
                    .font(.system(size: isCompact ? 20 : 25, weight: .bold, design: .rounded))
                    .foregroundStyle(primaryTextColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if !profile.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(profile.subtitle)
                    .font(.system(size: isCompact ? 12 : 13.5, weight: .medium))
                    .foregroundStyle(secondaryTextColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if !profile.bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(profile.bio)
                    .font(.system(size: isCompact ? 11.5 : 12.5))
                    .foregroundStyle(secondaryTextColor.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func avatarView(diameter: CGFloat) -> some View {
        ZStack {
            if let url = store.resolveBackCardAssetURL(fileName: profile.avatarImageFileName),
               let nsImage = BackCardImageCache.image(at: url, maxPixelSize: 256) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(
                        usesLightForeground
                            ? Color.white.opacity(0.18)
                            : accentColor.opacity(0.16)
                    )
                    .frame(width: diameter, height: diameter)
                    .overlay(
                        Image(systemName: profile.avatarSymbol)
                            .font(.system(size: diameter * 0.42, weight: .semibold))
                            .foregroundStyle(usesLightForeground ? .white : accentColor)
                    )
            }
        }
        .overlay(
            Circle()
                .strokeBorder(
                    usesLightForeground ? Color.white.opacity(0.45) : Color.primary.opacity(0.12),
                    lineWidth: 1.5
                )
        )
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }

    // MARK: - 底部可点击一键复制的标签胶囊

    private var tagsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(profile.tags) { tag in
                    BackCardTagPill(
                        tag: tag,
                        usesLightForeground: usesLightForeground
                    ) {
                        copyTag(tag)
                    }
                }
            }
            .padding(.horizontal, 4)
            .background(HorizontalWheelScrollBridge())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 悬停右上角极简角标操作栏

    private var hoverActionToolbar: some View {
        HStack(spacing: 5) {
            backActionButton(
                systemName: "arrow.triangle.2.circlepath",
                isActive: false,
                helpText: "翻回文件收纳面 (⌘B)"
            ) {
                store.toggleFlipSide()
            }

            backActionButton(
                systemName: "pencil",
                isActive: false,
                helpText: "编辑背面名片"
            ) {
                controller.isBackCardEditorPresented = true
            }

            backActionButton(
                systemName: store.isPinned ? "pin.fill" : "pin",
                isActive: store.isPinned,
                helpText: store.isPinned ? "取消常驻展开（失焦自动收起）" : "钉住名片常驻桌面"
            ) {
                store.isPinned.toggle()
                store.showToast(store.isPinned ? "已锁定名片常驻桌面" : "已取消锁定，失焦将自动收起")
            }

            backActionButton(
                systemName: "chevron.up",
                isActive: false,
                helpText: "收起为桌面小卡片"
            ) {
                controller.collapse()
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(usesLightForeground ? Color.black.opacity(0.32) : Color.primary.opacity(0.08))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(usesLightForeground ? 0.22 : 0.14), lineWidth: 0.75)
        )
    }

    private func backActionButton(
        systemName: String,
        isActive: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(
                    isActive
                        ? accentColor
                        : (usesLightForeground ? Color.white.opacity(0.92) : Color.primary.opacity(0.8))
                )
                .frame(width: 24, height: 22)
                .background(
                    Circle()
                        .fill(isActive ? Color.white.opacity(usesLightForeground ? 0.24 : 0.14) : .clear)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private func copyTag(_ tag: BackCardTag) {
        let text = tag.effectiveCopyText
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        store.showToast("已复制：\(text)")
    }

    private var primaryTextColor: Color {
        usesLightForeground ? .white : .primary
    }

    private var secondaryTextColor: Color {
        usesLightForeground ? Color.white.opacity(0.78) : .secondary
    }
}

private struct BackCardTagPill: View {
    let tag: BackCardTag
    let usesLightForeground: Bool
    let onTap: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(tag.label)
                    .font(.system(size: 11.5, weight: .medium))
                if isHovering {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 9.5))
                }
            }
            .foregroundStyle(usesLightForeground ? Color.white.opacity(0.94) : .primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        usesLightForeground
                            ? Color.white.opacity(isHovering ? 0.26 : 0.16)
                            : Color.primary.opacity(isHovering ? 0.13 : 0.08)
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        usesLightForeground ? Color.white.opacity(0.24) : Color.primary.opacity(0.1),
                        lineWidth: 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .help("点击复制：\(tag.effectiveCopyText)")
    }
}

private struct BackCornerGripIndicator: View {
    let isLight: Bool

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: size.width - 9, y: size.height - 1))
            path.addLine(to: CGPoint(x: size.width - 1, y: size.height - 9))
            path.move(to: CGPoint(x: size.width - 5, y: size.height - 1))
            path.addLine(to: CGPoint(x: size.width - 1, y: size.height - 5))
            context.stroke(
                path,
                with: .color(isLight ? Color.white.opacity(0.45) : Color.primary.opacity(0.28)),
                style: StrokeStyle(lineWidth: 1.3, lineCap: .round)
            )
        }
        .frame(width: 12, height: 12)
    }
}
