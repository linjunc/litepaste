//
//  ClipboardStore.swift
//  litepaste
//

import SwiftUI
import Combine
import AppKit
import SwiftData

/// Manages clipboard history — listening, storing, deduplicating
@MainActor
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()
    
    @Published var items: [ClipboardItem] = []
    
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var modelContainer: ModelContainer?
    private var modelContext: ModelContext?
    
    private init() {
        setupSwiftData()
        loadItems()
        startListening()
    }
    
    // MARK: - SwiftData
    
    private func setupSwiftData() {
        do {
            let schema = Schema([ClipboardItem.self])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            modelContainer = try ModelContainer(for: schema, configurations: config)
            modelContext = modelContainer?.mainContext
        } catch {
            print("[ClipboardStore] SwiftData init error: \(error)")
        }
    }
    
    private func loadItems() {
        guard let context = modelContext else { return }
        do {
            var descriptor = FetchDescriptor<ClipboardItem>(
                sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
            )
            descriptor.fetchLimit = AppSettings.shared.maxHistoryCount
            items = try context.fetch(descriptor)
        } catch {
            print("[ClipboardStore] Fetch error: \(error)")
        }
    }
    
    // MARK: - Listening
    
    func startListening() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkPasteboard()
            }
        }
    }
    
    func stopListening() {
        timer?.invalidate()
        timer = nil
    }
    
    private func checkPasteboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        
        guard let types = pb.types else { return }
        
        // Ignore our own paste events
        if types.contains(.string), let text = pb.string(forType: .string), !text.isEmpty {
            addItem(contentType: .text, text: text, imageData: nil)
        } else if types.contains(.png), let data = pb.data(forType: .png) {
            addItem(contentType: .image, text: "", imageData: data)
        } else if types.contains(.fileURL), let urlStr = pb.string(forType: .fileURL) {
            addItem(contentType: .file, text: urlStr, imageData: nil)
        } else if types.contains(.rtf), let text = pb.string(forType: .rtf) {
            addItem(contentType: .text, text: text, imageData: nil)
        }
    }
    
    func addItem(contentType: ClipboardItemType, text: String, imageData: Data?) {
        let hash = ClipboardItem.computeHash(text: text, imageData: imageData)
        
        // Move duplicate to top instead of adding
        if let existingIndex = items.firstIndex(where: { $0.contentHash == hash }) {
            let existing = items.remove(at: existingIndex)
            items.insert(existing, at: 0)
            return
        }
        
        guard let context = modelContext else { return }
        
        let item = ClipboardItem(
            contentType: contentType,
            textPreview: text,
            imageData: imageData,
            contentHash: hash
        )
        
        context.insert(item)
        try? context.save()
        
        items.insert(item, at: 0)
        trimIfNeeded()
    }
    
    private func trimIfNeeded() {
        let maxCount = AppSettings.shared.maxHistoryCount
        guard items.count > maxCount, let context = modelContext else { return }
        
        let toRemove = items.suffix(items.count - maxCount)
        for item in toRemove {
            context.delete(item)
            items.removeAll { $0.id == item.id }
        }
        try? context.save()
    }
    
    // MARK: - Actions
    
    func delete(_ item: ClipboardItem) {
        guard let context = modelContext else { return }
        context.delete(item)
        try? context.save()
        items.removeAll { $0.id == item.id }
    }
    
    func clearAll() {
        guard let context = modelContext else { return }
        for item in items {
            context.delete(item)
        }
        try? context.save()
        items.removeAll()
    }
}

// MARK: - Clipboard Item Model

enum ClipboardItemType: String, Codable {
    case text
    case image
    case file
}

@Model
final class ClipboardItem: Identifiable {
    var id: UUID
    var contentTypeRaw: String
    var textPreview: String
    var imageData: Data?
    var contentHash: String
    var timestamp: Date
    
    var contentType: ClipboardItemType {
        ClipboardItemType(rawValue: contentTypeRaw) ?? .text
    }
    
    var typeName: String {
        switch contentType {
        case .text: return "文本"
        case .image: return "图片"
        case .file: return "文件"
        }
    }
    
    var formattedDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: timestamp, relativeTo: Date())
    }
    
    var thumbnailImage: NSImage? {
        guard contentType == .image, let data = imageData else { return nil }
        return NSImage(data: data)
    }
    
    /// Copy content to pasteboard without simulating Cmd+V
    func copyToPasteboard() {
        let pb = NSPasteboard.general
        pb.clearContents()
        
        switch contentType {
        case .text:
            pb.setString(textPreview, forType: .string)
        case .image:
            if let data = imageData {
                pb.setData(data, forType: .png)
            }
        case .file:
            pb.setString(textPreview, forType: .fileURL)
        }
    }
    
    /// Copy to pasteboard and simulate Cmd+V paste
    func paste() {
        copyToPasteboard()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
            keyDown?.flags = .maskCommand
            keyDown?.post(tap: .cghidEventTap)
            
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
            keyUp?.flags = .maskCommand
            keyUp?.post(tap: .cghidEventTap)
        }
    }
    
    init(contentType: ClipboardItemType, textPreview: String, imageData: Data?, contentHash: String) {
        self.id = UUID()
        self.contentTypeRaw = contentType.rawValue
        self.textPreview = textPreview
        self.imageData = imageData
        self.contentHash = contentHash
        self.timestamp = Date()
    }
    
    static func computeHash(text: String, imageData: Data?) -> String {
        var combined = text
        if let data = imageData {
            combined += data.base64EncodedString()
        }
        let hash = combined.hashValue
        return String(format: "%llx", UInt64(bitPattern: Int64(hash)))
    }
}
