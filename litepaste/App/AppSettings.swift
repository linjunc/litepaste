//
//  AppSettings.swift
//  litepaste
//

import Foundation
import Combine
import SwiftUI
import AppKit

/// User preferences persisted in UserDefaults
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    
    private let defaults = UserDefaults.standard
    
    // MARK: - Hotkey Settings
    
    @Published var screenshotKeyCode: Int {
        didSet { defaults.set(screenshotKeyCode, forKey: Keys.screenshotKeyCode) }
    }
    
    @Published var screenshotModifiers: Int {
        didSet { defaults.set(screenshotModifiers, forKey: Keys.screenshotModifiers) }
    }
    
    @Published var clipboardKeyCode: Int {
        didSet { defaults.set(clipboardKeyCode, forKey: Keys.clipboardKeyCode) }
    }
    
    @Published var clipboardModifiers: Int {
        didSet { defaults.set(clipboardModifiers, forKey: Keys.clipboardModifiers) }
    }
    
    // MARK: - Annotation Settings
    
    @Published var annotationColor: String {
        didSet { defaults.set(annotationColor, forKey: Keys.annotationColor) }
    }
    
    @Published var lineWidth: Double {
        didSet { defaults.set(lineWidth, forKey: Keys.lineWidth) }
    }
    
    @Published var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: Keys.fontSize) }
    }
    
    // MARK: - Clipboard Settings
    
    @Published var maxHistoryCount: Int {
        didSet { defaults.set(maxHistoryCount, forKey: Keys.maxHistoryCount) }
    }
    
    @Published var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Keys.launchAtLogin) }
    }
    
    // MARK: - Export Settings
    
    @Published var enableShadow: Bool {
        didSet { defaults.set(enableShadow, forKey: Keys.enableShadow) }
    }
    
    @Published var cornerRadius: Double {
        didSet { defaults.set(cornerRadius, forKey: Keys.cornerRadius) }
    }
    
    // MARK: - Annotation Colors
    
    static let annotationColors: [(String, Color)] = [
        ("红", .red),
        ("橙", .orange),
        ("黄", .yellow),
        ("绿", .green),
        ("青", .mint),
        ("蓝", .blue),
        ("紫", .purple),
        ("白", .white),
        ("黑", .black),
    ]
    
    var currentAnnotationColor: NSColor {
        let color = Self.annotationColors.first { $0.0 == annotationColor }?.1 ?? .red
        return NSColor(color)
    }
    
    // MARK: - Init
    
    private init() {
        let d = UserDefaults.standard
        
        // Hotkeys: default ⌘⇧A for screenshot, ⌘⇧V for clipboard
        self.screenshotKeyCode = d.object(forKey: Keys.screenshotKeyCode) as? Int ?? 0  // A key
        self.screenshotModifiers = d.object(forKey: Keys.screenshotModifiers) as? Int ?? 0x60000  // cmd+shift
        self.clipboardKeyCode = d.object(forKey: Keys.clipboardKeyCode) as? Int ?? 9   // V key
        self.clipboardModifiers = d.object(forKey: Keys.clipboardModifiers) as? Int ?? 0x60000
        
        self.annotationColor = d.string(forKey: Keys.annotationColor) ?? "红"
        self.lineWidth = d.object(forKey: Keys.lineWidth) as? Double ?? 3.0
        self.fontSize = d.object(forKey: Keys.fontSize) as? Double ?? 18.0
        
        self.maxHistoryCount = d.object(forKey: Keys.maxHistoryCount) as? Int ?? 500
        self.launchAtLogin = d.bool(forKey: Keys.launchAtLogin)
        
        self.enableShadow = d.object(forKey: Keys.enableShadow) as? Bool ?? true
        self.cornerRadius = d.object(forKey: Keys.cornerRadius) as? Double ?? 8.0
    }
    
    private enum Keys {
        static let screenshotKeyCode = "screenshotKeyCode"
        static let screenshotModifiers = "screenshotModifiers"
        static let clipboardKeyCode = "clipboardKeyCode"
        static let clipboardModifiers = "clipboardModifiers"
        static let annotationColor = "annotationColor"
        static let lineWidth = "lineWidth"
        static let fontSize = "fontSize"
        static let maxHistoryCount = "maxHistoryCount"
        static let launchAtLogin = "launchAtLogin"
        static let enableShadow = "enableShadow"
        static let cornerRadius = "cornerRadius"
    }
}
