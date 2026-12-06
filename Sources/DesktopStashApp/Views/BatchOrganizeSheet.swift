import DesktopStashCore
import SwiftUI

/// “整理桌面”批量勾选面板：扫描 ~/Desktop 顶层所有项，支持一键全选文件夹收纳或批量还原
struct BatchOrganizeSheet: View {
    enum FilterTab: String, CaseIterable {
        case unsorted = "待整理"
        case all = "桌面全部"
        case organized = "已归类"
    }

    @ObservedObject var store: DesktopStashStore
    @Environment(\.dismiss) private var dismiss

    @State private var candidates: [DesktopCandidateItem] = []
    @State private var selectedFileNames: Set<String> = []
    @State private var filterTab: FilterTab = .unsorted
    @State private var targetGroupID: UUID? = nil

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            filterBar
            Divider()
            candidateList
            Divider()
            bottomActionBar
        }
        .frame(width: 540, height: 420)
        .onAppear {
            reloadCandidates()
            targetGroupID = store.selectedGroupID ?? store.groups.first?.id
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("批量整理桌面虚拟分组")
                    .font(.system(size: 15, weight: .semibold))
                Text("扫描路径: \(store.desktopURL.path)（访达内原样可见，此处仅做快速分类）")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("完成") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(14)
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $filterTab) {
                ForEach(FilterTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 250)

            Spacer()

            Button("全选桌面文件夹") {
                let folders = filteredCandidates.filter { $0.isDirectory }.map(\.fileName)
                selectedFileNames.formUnion(folders)
            }
            .controlSize(.small)

            Button(selectedFileNames.isEmpty ? "全选当前" : "清空选择") {
                if selectedFileNames.isEmpty {
                    selectedFileNames = Set(filteredCandidates.map(\.fileName))
                } else {
                    selectedFileNames.removeAll()
                }
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var candidateList: some View {
        Group {
            if filteredCandidates.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "sparkles")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(filterTab == .unsorted ? "所有桌面项目都已完成分组归类" : "当前筛选下暂无条目")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                AutoHidingVerticalScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredCandidates) { item in
                            HStack(spacing: 10) {
                                Toggle("", isOn: Binding(
                                    get: { selectedFileNames.contains(item.fileName) },
                                    set: { checked in
                                        if checked {
                                            selectedFileNames.insert(item.fileName)
                                        } else {
                                            selectedFileNames.remove(item.fileName)
                                        }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()

                                Image(nsImage: SystemIconLoader.icon(for: item.url, size: 24))
                                    .resizable()
                                    .frame(width: 22, height: 22)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.fileName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(item.isDirectory ? "文件夹" : "文件")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if item.isStashed {
                                    let groupName = store.groups.first(where: { $0.id == item.groupID })?.name ?? "待整理"
                                    let isOrganized = item.groupID != nil && item.groupID != StashGroup.defaultUnsortedID
                                    Text(groupName)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(isOrganized ? .green : .secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill((isOrganized ? Color.green : Color.primary).opacity(isOrganized ? 0.14 : 0.07)))
                                } else {
                                    Text("未分组")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selectedFileNames.contains(item.fileName) ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.03))
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if selectedFileNames.contains(item.fileName) {
                                    selectedFileNames.remove(item.fileName)
                                } else {
                                    selectedFileNames.insert(item.fileName)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(selectedFileNames.count) 项")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 6) {
                Text("目标分组:")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                Picker("", selection: $targetGroupID) {
                    ForEach(store.groups) { group in
                        Text(group.name).tag(Optional(group.id))
                    }
                }
                .frame(width: 125)
            }

            Button("移回待整理") {
                let names = Array(selectedFileNames)
                store.unstash(fileNames: names)
                selectedFileNames.removeAll()
                reloadCandidates()
            }
            .disabled(selectedOrganizedCount == 0)

            Button("归类到分组") {
                let urls = filteredCandidates
                    .filter { selectedFileNames.contains($0.fileName) }
                    .map(\.url)
                store.stash(urls: urls, intoGroup: targetGroupID)
                selectedFileNames.removeAll()
                reloadCandidates()
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedFileNames.isEmpty)
        }
        .padding(14)
    }

    private var filteredCandidates: [DesktopCandidateItem] {
        switch filterTab {
        case .unsorted:
            return candidates.filter { $0.groupID == nil || $0.groupID == StashGroup.defaultUnsortedID }
        case .all:
            return candidates
        case .organized:
            return candidates.filter { $0.groupID != nil && $0.groupID != StashGroup.defaultUnsortedID }
        }
    }

    private var selectedOrganizedCount: Int {
        candidates.filter {
            $0.groupID != nil && $0.groupID != StashGroup.defaultUnsortedID && selectedFileNames.contains($0.fileName)
        }.count
    }

    private func reloadCandidates() {
        candidates = store.scanDesktopCandidates()
    }
}
