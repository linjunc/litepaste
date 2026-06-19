//
//  HotkeyManager.swift
//  litepaste
//

import Carbon
import AppKit
import Combine

/// Manages global hotkey registration using Carbon Event Manager
final class HotkeyManager {
    static let shared = HotkeyManager()
    
    private var screenshotHotkeyRef: EventHotKeyRef?
    private var clipboardHotkeyRef: EventHotKeyRef?
    private var cancellables = Set<AnyCancellable>()
    
    private init() {}
    
    // MARK: - Registration
    
    func registerScreenshotHotkey() {
        registerHotkey(
            keyCode: UInt32(AppSettings.shared.screenshotKeyCode),
            modifiers: UInt32(AppSettings.shared.screenshotModifiers),
            id: EventHotKeyID(signature: hotkeySig, id: 1)
        ) { [weak self] ref in
            self?.screenshotHotkeyRef = ref
        }
    }
    
    func registerClipboardHotkey() {
        registerHotkey(
            keyCode: UInt32(AppSettings.shared.clipboardKeyCode),
            modifiers: UInt32(AppSettings.shared.clipboardModifiers),
            id: EventHotKeyID(signature: hotkeySig, id: 2)
        ) { [weak self] ref in
            self?.clipboardHotkeyRef = ref
        }
    }
    
    func reregisterAll() {
        unregisterAll()
        registerScreenshotHotkey()
        registerClipboardHotkey()
    }
    
    func unregisterAll() {
        if let ref = screenshotHotkeyRef {
            UnregisterEventHotKey(ref)
            screenshotHotkeyRef = nil
        }
        if let ref = clipboardHotkeyRef {
            UnregisterEventHotKey(ref)
            clipboardHotkeyRef = nil
        }
    }
    
    // MARK: - Private
    
    private var hotkeySig: FourCharCode {
        var sig: FourCharCode = 0
        withUnsafeMutableBytes(of: &sig) { raw in
            raw[0] = UInt8(ascii: "L")
            raw[1] = UInt8(ascii: "P")
            raw[2] = UInt8(ascii: "S")
            raw[3] = UInt8(ascii: "T")
        }
        return sig
    }
    
    private func registerHotkey(
        keyCode: UInt32,
        modifiers: UInt32,
        id: EventHotKeyID,
        store: @escaping (EventHotKeyRef?) -> Void
    ) {
        var gMyHotKeyRef: EventHotKeyRef?
        
        // Install global event handler
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: OSType(kEventHotKeyPressed)
        )
        
        InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, eventRef, _) -> OSStatus in
                guard let eventRef = eventRef else { return -1 }
                
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                
                if err == noErr {
                    DispatchQueue.main.async {
                        switch hotKeyID.id {
                        case 1:
                            ScreenCaptureManager.shared.startCapture()
                        case 2:
                            // Show clipboard history
                            if let appDelegate = NSApp.delegate as? AppDelegate {
                                appDelegate.showClipboardPanel()
                            }
                        default:
                            break
                        }
                    }
                }
                
                return noErr
            },
            1,
            &eventType,
            nil,
            nil
        )
        
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &gMyHotKeyRef
        )
        
        if status == noErr {
            store(gMyHotKeyRef)
        } else {
            print("[Hotkey] Failed to register hotkey id=\(id.id), status=\(status)")
        }
    }
}
