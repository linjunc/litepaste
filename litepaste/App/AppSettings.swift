//
//  AppSettings.swift
//  litepaste
//

import Foundation
import SwiftUI
import AppKit

/// User preferences persisted in UserDefaults
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    
    private let defaults = UserDefaults.standard
    
    // MARK: - Hotkey Settings
    
    @Published var clipboardKeyCode: Int {
        didSet { defaults.set(clipboardKeyCode, forKey: Keys.clipboardKeyCode) }
    }
    
    @Published var clipboardModifiers: Int {
        didSet { defaults.set(clipboardModifiers, forKey: Keys.clipboardModifiers) }
    }
    
    @Published var screenshotKeyCode: Int {
        didSet { defaults.set(screenshotKeyCode, forKey: Keys.screenshotKeyCode) }
    }
    
    @Published var screenshotModifiers: Int {
        didSet { defaults.set(screenshotModifiers, forKey: Keys.screenshotModifiers) }
    }
    
    // MARK: - Clipboard Settings
    
    @Published var maxHistoryCount: Int {
        didSet { defaults.set(maxHistoryCount, forKey: Keys.maxHistoryCount) }
    }
    
    @Published var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Keys.launchAtLogin) }
    }
    
    @Published var pasteDirectly: Bool {
        didSet { defaults.set(pasteDirectly, forKey: Keys.pasteDirectly) }
    }
    
    @Published var showImagePreview: Bool {
        didSet { defaults.set(showImagePreview, forKey: Keys.showImagePreview) }
    }
    
    @Published var addRoundedCorners: Bool {
        didSet { defaults.set(addRoundedCorners, forKey: Keys.addRoundedCorners) }
    }
    
    // MARK: - Init
    
    private init() {
        let d = UserDefaults.standard
        
        let defaultMods = Int(NSEvent.ModifierFlags.command.union(.shift).rawValue)
        
        var clipboardMods = d.object(forKey: Keys.clipboardModifiers) as? Int ?? defaultMods
        clipboardMods = Self.migrateCarbonMods(clipboardMods)
        
        let defaultScreenshotMods = Int(NSEvent.ModifierFlags.command.union(.shift).rawValue)
        var screenshotMods = d.object(forKey: Keys.screenshotModifiers) as? Int ?? defaultScreenshotMods
        screenshotMods = Self.migrateCarbonMods(screenshotMods)
        
        self.clipboardKeyCode = d.object(forKey: Keys.clipboardKeyCode) as? Int ?? 9   // V key
        self.clipboardModifiers = clipboardMods
        
        self.screenshotKeyCode = d.object(forKey: Keys.screenshotKeyCode) as? Int ?? 1   // S key
        self.screenshotModifiers = screenshotMods
        
        self.maxHistoryCount = d.object(forKey: Keys.maxHistoryCount) as? Int ?? 500
        self.launchAtLogin = d.bool(forKey: Keys.launchAtLogin)
        self.pasteDirectly = d.object(forKey: Keys.pasteDirectly) as? Bool ?? true
        self.showImagePreview = d.object(forKey: Keys.showImagePreview) as? Bool ?? true
        self.addRoundedCorners = d.object(forKey: Keys.addRoundedCorners) as? Bool ?? true
    }
    
    private enum Keys {
        static let clipboardKeyCode = "clipboardKeyCode"
        static let clipboardModifiers = "clipboardModifiers"
        static let screenshotKeyCode = "screenshotKeyCode"
        static let screenshotModifiers = "screenshotModifiers"
        static let maxHistoryCount = "maxHistoryCount"
        static let launchAtLogin = "launchAtLogin"
        static let pasteDirectly = "pasteDirectly"
        static let showImagePreview = "showImagePreview"
        static let addRoundedCorners = "addRoundedCorners"
    }
    
    private static func migrateCarbonMods(_ raw: Int) -> Int {
        if raw & 0xF00000 != 0 { return raw }
        var flags = NSEvent.ModifierFlags()
        if raw & 0x0100 != 0 { flags.insert(.command) }
        if raw & 0x0200 != 0 { flags.insert(.shift) }
        if raw & 0x0800 != 0 { flags.insert(.option) }
        if raw & 0x1000 != 0 { flags.insert(.control) }
        return Int(flags.rawValue)
    }
}
