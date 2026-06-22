//
//  HotkeyManager.swift
//  litepaste
//

import AppKit
import Combine
import Carbon.HIToolbox

/// Manages global hotkey registration using system hotkey APIs
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()
    private static let hotKeySignature = OSType(bitPattern: 0x6C707473)
    
    private var localMonitor: Any?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    
    private init() {
        registerAll()
    }
    
    func reregisterAll() {
        unregisterAll()
        registerAll()
    }
    
    func unregisterAll() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
        hotKeyRefs.forEach { UnregisterEventHotKey($0) }
        hotKeyRefs.removeAll()
        
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }
    
    // MARK: - Private
    
    private func registerAll() {
        let settings = AppSettings.shared
        registerSystemHotkey(id: 1, keyCode: settings.clipboardKeyCode, modifiers: settings.clipboardModifiers)
        registerSystemHotkey(id: 2, keyCode: settings.screenshotKeyCode, modifiers: settings.screenshotModifiers)
        
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if NSApp.keyWindow?.firstResponder is NSTextView {
                return event
            }
            
            return event
        }
    }

    private func registerSystemHotkey(id: UInt32, keyCode: Int, modifiers: Int) {
        let carbonMods = carbonModifierFlags(from: NSEvent.ModifierFlags(rawValue: UInt(modifiers)))
        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: id)
        var hotKeyRef: EventHotKeyRef?
        
        let status = RegisterEventHotKey(UInt32(keyCode), carbonMods, hotKeyID, GetEventDispatcherTarget(), 0, &hotKeyRef)
        guard status == noErr, let hotKeyRef else {
            print("[HotkeyManager] Failed to register hotkey id=\(id), status=\(status)")
            return
        }
        
        hotKeyRefs.append(hotKeyRef)
        installEventHandlerIfNeeded()
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerProcPtr = { _, eventRef, _ in
            guard let eventRef else { return noErr }
            
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            
            guard status == noErr else { return status }
            
            Task { @MainActor in
                guard let appDelegate = NSApp.delegate as? AppDelegate else { return }
                switch hotKeyID.id {
                case 1:
                    appDelegate.showClipboardPanelFromHotkey()
                case 2:
                    appDelegate.startScreenshot()
                default:
                    break
                }
            }
            
            return noErr
        }
        
        let status = InstallEventHandler(GetEventDispatcherTarget(), callback, 1, &eventType, nil, &eventHandlerRef)
        if status != noErr {
            print("[HotkeyManager] Failed to install event handler: \(status)")
        }
    }

    private func carbonModifierFlags(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbonFlags: UInt32 = 0
        if flags.contains(.command) { carbonFlags |= UInt32(cmdKey) }
        if flags.contains(.option) { carbonFlags |= UInt32(optionKey) }
        if flags.contains(.control) { carbonFlags |= UInt32(controlKey) }
        if flags.contains(.shift) { carbonFlags |= UInt32(shiftKey) }
        return carbonFlags
    }
}
