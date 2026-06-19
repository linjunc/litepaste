//
//  ClipboardHistoryView.swift
//  litepaste
//

import SwiftUI

struct ClipboardHistoryView: View {
    @StateObject private var store = ClipboardStore.shared
    @State private var searchText = ""
    
    var filteredItems: [ClipboardItem] {
        if searchText.isEmpty {
            return store.items
        }
        return store.items.filter {
            $0.textPreview.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("剪贴板历史")
                    .font(.headline)
                Spacer()
                Button(action: { store.clearAll() }) {
                    Image(systemName: "trash")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .help("清空全部")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            
            Divider()
            
            // Search
            TextField("搜索...", text: $searchText)
                .textFieldStyle(.plain)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor))
                .cornerRadius(6)
                .padding(8)
            
            // List
            if filteredItems.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary)
                    Text("暂无历史记录")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("复制内容后将自动出现在这里")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            } else {
                List {
                    ForEach(filteredItems) { item in
                        ClipboardItemRow(item: item)
                            .onTapGesture {
                                item.paste()
                                // Close popover
                                if let appDelegate = NSApp.delegate as? AppDelegate {
                                    appDelegate.closePopover()
                                }
                            }
                            .contextMenu {
                                Button("粘贴") { item.paste() }
                                Button("删除") { store.delete(item) }
                            }
                    }
                    .onDelete { indexSet in
                        for i in indexSet {
                            store.delete(filteredItems[i])
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .frame(minWidth: 300, minHeight: 300)
    }
}

// MARK: - Clipboard Item Row

struct ClipboardItemRow: View {
    let item: ClipboardItem
    
    var body: some View {
        HStack(spacing: 10) {
            // Type icon
            Image(systemName: item.typeIcon)
                .font(.title3)
                .foregroundColor(.accentColor)
                .frame(width: 28)
            
            VStack(alignment: .leading, spacing: 3) {
                Text(item.textPreview.isEmpty ? item.typeName : item.textPreview)
                    .font(.system(size: 12))
                    .lineLimit(2)
                    .foregroundColor(.primary)
                
                Text(item.formattedDate)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // Thumbnail for images
            if item.contentType == .image, let nsImage = item.thumbnailImage {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 36, height: 36)
                    .cornerRadius(4)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    ClipboardHistoryView()
}
