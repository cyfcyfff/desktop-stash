import AppKit
import DesktopStashCore
import SwiftUI
import UniformTypeIdentifiers

/// 所见即所得的背面名片编辑器弹窗
struct BackCardEditorSheet: View {
    @ObservedObject var store: DesktopStashStore
    @ObservedObject var controller: DesktopWindowController
    @Environment(\.dismiss) private var dismiss

    @State private var draft: BackCardProfile = BackCardProfile()
    @State private var newTagLabel: String = ""
    @State private var newTagCopyValue: String = ""

    private let avatarSymbols = [
        "sparkles", "person.fill", "graduationcap.fill", "laptopcomputer",
        "cpu.fill", "flame.fill", "star.fill", "leaf.fill"
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("自定义背面名片 · \(controller.cardDescriptor.title)")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("完成") {
                    store.updateBackCardProfile(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            Form {
                Section("基本信息") {
                    TextField("主标题 / 昵称", text: $draft.displayName)
                    TextField("副标题 / 身份头衔", text: $draft.subtitle)
                    TextField("个性签名 / 座右铭", text: $draft.bio)
                }

                Section("头像设置") {
                    Toggle("显示圆形头像", isOn: $draft.showAvatar)

                    if draft.showAvatar {
                        HStack(spacing: 8) {
                            Button("选择本地头像照片...") {
                                pickImage(isAvatar: true)
                            }
                            .controlSize(.small)

                            if draft.avatarImageFileName != nil {
                                Button("改用图标") {
                                    store.clearBackCardImage(isAvatar: true)
                                    draft = store.backCardProfile
                                }
                                .controlSize(.small)
                            }
                            Spacer()
                        }

                        if draft.avatarImageFileName == nil {
                            HStack(spacing: 6) {
                                ForEach(avatarSymbols, id: \.self) { symbol in
                                    let active = draft.avatarSymbol == symbol
                                    Button {
                                        draft.avatarSymbol = symbol
                                    } label: {
                                        Image(systemName: symbol)
                                            .font(.system(size: 12))
                                            .foregroundStyle(active ? .white : .secondary)
                                            .frame(width: 28, height: 26)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(active ? controller.cardDescriptor.accentTheme.swiftUIColor : Color.primary.opacity(0.07))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                Section("背景风格") {
                    Picker("背景类型", selection: $draft.backgroundStyle) {
                        ForEach(BackCardBackgroundStyle.allCases, id: \.self) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)

                    if draft.backgroundStyle == .presetGradient {
                        HStack(spacing: 10) {
                            ForEach(BackCardGradientPreset.allCases, id: \.self) { preset in
                                let active = draft.gradientPreset == preset
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: preset.gradientColors,
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(height: 30)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(active ? Color.white : Color.clear, lineWidth: 2)
                                    )
                                    .shadow(color: active ? Color.black.opacity(0.28) : .clear, radius: 3)
                                    .help(preset.displayName)
                                    .onTapGesture {
                                        draft.gradientPreset = preset
                                    }
                            }
                        }
                    } else if draft.backgroundStyle == .customImage {
                        HStack(spacing: 8) {
                            Button("选择背景图片...") {
                                pickImage(isAvatar: false)
                            }
                            .controlSize(.small)

                            if draft.backgroundImageFileName != nil {
                                Button("清除背景图", role: .destructive) {
                                    store.clearBackCardImage(isAvatar: false)
                                    draft = store.backCardProfile
                                }
                                .controlSize(.small)
                            }
                            Spacer()
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("背景模糊度")
                                Spacer()
                                Text("\(Int(draft.backgroundBlur))")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $draft.backgroundBlur, in: 0...20, step: 1)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("背景暗度（保证文字清晰）")
                                Spacer()
                                Text("\(Int(draft.backgroundDimming * 100))%")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $draft.backgroundDimming, in: 0...0.65, step: 0.05)
                        }
                    }
                }

                Section("底部自定义标签（点击名片上的标签可一键复制）") {
                    if !draft.tags.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(draft.tags) { tag in
                                HStack(spacing: 8) {
                                    Text(tag.label)
                                        .font(.system(size: 12, weight: .medium))
                                    if !tag.copyValue.isEmpty && tag.copyValue != tag.label {
                                        Text("→ \(tag.copyValue)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Button {
                                        draft.tags.removeAll { $0.id == tag.id }
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        TextField("标签显示名（如 GitHub）", text: $newTagLabel)
                        TextField("点击复制的内容（可选）", text: $newTagCopyValue)
                        Button("添加") {
                            let label = newTagLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !label.isEmpty else { return }
                            let copy = newTagCopyValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            draft.tags.append(BackCardTag(label: label, copyValue: copy))
                            newTagLabel = ""
                            newTagCopyValue = ""
                        }
                        .controlSize(.small)
                        .disabled(newTagLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 520, height: 520)
        .onAppear {
            draft = store.backCardProfile
        }
        .onChange(of: draft) { _, newValue in
            // 实时同步写回 store，让背后展示的名片即时预览变化
            store.updateBackCardProfile(newValue)
        }
    }

    private func pickImage(isAvatar: Bool) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = isAvatar ? "设为名片头像" : "设为名片背景"
        if panel.runModal() == .OK, let url = panel.url {
            store.updateBackCardProfile(draft)
            store.importBackCardImage(from: url, isAvatar: isAvatar)
            draft = store.backCardProfile
        }
    }
}
