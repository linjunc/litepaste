//
//  ClipboardHistoryView.swift
//  litepaste
//

import SwiftUI

struct ClipboardHistoryView: View {
    @StateObject private var store = ClipboardStore.shared
    @State private var searchText = ""
    @State private var selectedItemID: UUID?
    @State private var selectedIndex: Int = 0
    @FocusState private var isSearchFocused: Bool

    var onClose: (() -> Void)?

    private var filteredItems: [ClipboardItem] {
        if searchText.isEmpty {
            return store.items
        }
        return store.items.filter {
            $0.textPreview.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)

            VStack(spacing: 0) {
                headerView

                Divider().opacity(0.5)

                contentView
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)

                if !store.items.isEmpty {
                    Divider().opacity(0.5)
                    footerView
                }
            }
        }
        .frame(minWidth: 860, minHeight: 280)
        .padding(12)
        .background(
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor).opacity(0.97),
                    Color(nsColor: .controlBackgroundColor).opacity(0.86)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                isSearchFocused = true
            }
            syncSelection()
        }
        .onChange(of: filteredItems.map(\.id)) { _, _ in
            syncSelection()
        }
        .onReceive(NotificationCenter.default.publisher(for: .clipboardPanelArrowKey)) { notification in
            guard let direction = notification.userInfo?["direction"] as? String else { return }
            moveSelection(direction == "left" ? -1 : 1)
        }
        .onMoveCommand { direction in
            switch direction {
            case .left:
                moveSelection(-1)
            case .right:
                moveSelection(1)
            default:
                break
            }
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)

            TextField("搜索剪贴板…", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFocused)
                .onSubmit {
                    pasteFirstItem()
                }

            if !searchText.isEmpty {
                Button(action: { searchText = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.04))
    }

    // MARK: - Content

    @ViewBuilder
    private var contentView: some View {
        if filteredItems.isEmpty {
            emptyStateView
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(Array(filteredItems.enumerated()), id: \.element.id) { index, item in
                        ClipboardItemCard(
                            item: item,
                            isSelected: index == selectedIndex,
                            onPaste: { pasteItem(item) },
                            onCopy: { copyItem(item) },
                            onDelete: {
                                store.delete(item)
                                syncSelection()
                            }
                        )
                        .onTapGesture {
                            selectedIndex = index
                            selectedItemID = item.id
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: store.items.isEmpty ? "clipboard" : "magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundColor(.secondary.opacity(0.5))

            Text(store.items.isEmpty ? "暂无剪贴板历史" : "无匹配结果")
                .font(.system(size: 13))
                .foregroundColor(.secondary)

            if store.items.isEmpty {
                Text("复制内容后将自动出现在这里")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack {
            Text("\(store.items.count) 条记录")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            Spacer()

            Button("清空") {
                store.clearAll()
                syncSelection()
            }
            .font(.system(size: 11))
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    // MARK: - Actions

    private func syncSelection() {
        guard !filteredItems.isEmpty else {
            selectedIndex = 0
            selectedItemID = nil
            return
        }

        if let selectedItemID,
           let index = filteredItems.firstIndex(where: { $0.id == selectedItemID }) {
            selectedIndex = index
        } else {
            selectedIndex = 0
            selectedItemID = filteredItems[0].id
        }
    }

    private func moveSelection(_ delta: Int) {
        guard !filteredItems.isEmpty else { return }
        let next = max(0, min(filteredItems.count - 1, selectedIndex + delta))
        selectedIndex = next
        selectedItemID = filteredItems[next].id
    }

    private func pasteItem(_ item: ClipboardItem) {
        if AppSettings.shared.pasteDirectly {
            item.paste()
        } else {
            item.copyToPasteboard()
        }
        onClose?()
    }

    private func copyItem(_ item: ClipboardItem) {
        item.copyToPasteboard()
    }

    private func pasteFirstItem() {
        guard let first = filteredItems.first else { return }
        pasteItem(first)
    }
}

// MARK: - Clipboard Item Card

struct ClipboardItemCard: View {
    let item: ClipboardItem
    let isSelected: Bool
    let onPaste: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                typeIcon
                Spacer()
                Text(item.typeName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
            }

            Text(item.textPreview.isEmpty ? item.typeName : item.textPreview)
                .font(.system(size: 13))
                .lineLimit(5)
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if item.contentType == .image, let nsImage = item.thumbnailImage, AppSettings.shared.showImagePreview {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                HStack {
                    Text(item.formattedDate)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Spacer()
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 10))
                        .foregroundStyle(.quaternary)
                }
            }

            HStack(spacing: 10) {
                Button("粘贴", action: onPaste)
                Button("复制", action: onCopy)
                Button("删除", role: .destructive, action: onDelete)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11))
        }
        .padding(14)
        .frame(width: 280, height: 180, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(isSelected ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    @ViewBuilder
    private var typeIcon: some View {
        let (icon, color) = typeIconInfo
        Image(systemName: icon)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 24, height: 24)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var typeIconInfo: (String, Color) {
        switch item.contentType {
        case .text:
            return ("text.alignleft", .blue)
        case .image:
            return ("photo", .orange)
        case .file:
            return ("doc", .green)
        }
    }
}

#Preview {
    ClipboardHistoryView()
}
