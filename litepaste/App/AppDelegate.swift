//
//  AppDelegate.swift
//  litepaste
//

import SwiftUI
import AppKit
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var clipboardPanel: ClipboardPanelController?
    private var settingsWindow: NSWindow?
    private var captureController: CaptureOverlayController?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusBar()
        _ = ClipboardStore.shared  // Initialize clipboard monitor
        _ = HotkeyManager.shared   // Initialize hotkey manager
    }
    
    // MARK: - Status Bar
    
    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "clipboard",
                accessibilityDescription: "litepaste"
            )
            button.action = #selector(statusBarButtonClicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }
    
    @objc private func statusBarButtonClicked(_ sender: Any?) {
        guard let event = NSApp.currentEvent else { return }
        
        if event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(
                NSMenuItem(title: "截图标注", action: #selector(startScreenshot), keyEquivalent: "")
            )
            menu.addItem(
                NSMenuItem(title: "剪贴板历史", action: #selector(toggleClipboardPanel), keyEquivalent: "")
            )
            menu.addItem(.separator())
            menu.addItem(
                NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
            )
            menu.addItem(.separator())
            menu.addItem(
                NSMenuItem(title: "退出 litepaste", action: #selector(quitApp), keyEquivalent: "q")
            )
            
            if let button = statusItem.button {
                let point = NSPoint(x: 0, y: button.bounds.height + 4)
                menu.popUp(positioning: nil, at: point, in: button)
            }
        } else {
            toggleClipboardPanel()
        }
    }
    
    // MARK: - Clipboard Panel
    
    @objc private func toggleClipboardPanel() {
        if let panel = clipboardPanel, panel.isVisible {
            panel.hide()
        } else {
            showClipboardPanel()
        }
    }
    
    private func showClipboardPanel() {
        if clipboardPanel == nil {
            clipboardPanel = ClipboardPanelController()
        }
        clipboardPanel?.show()
    }
    
    func showClipboardPanelFromHotkey() {
        showClipboardPanel()
    }
    
    func closeClipboardPanel() {
        clipboardPanel?.hide()
    }
    
    // MARK: - Screenshot
    
    @objc func startScreenshot() {
        if captureController != nil { return } // Already capturing
        
        let controller = CaptureOverlayController()
        controller.onCaptureComplete = { [weak self] image in
            self?.handleScreenshotComplete(image)
            self?.captureController = nil
        }
        controller.onCancel = { [weak self] in
            self?.captureController = nil
        }
        self.captureController = controller
        
        Task {
            await controller.show()
        }
    }
    
    private func handleScreenshotComplete(_ image: NSImage) {
        // Copy to clipboard
        let pb = NSPasteboard.general
        pb.clearContents()
        
        if let tiffData = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            pb.setData(pngData, forType: .png)
        }
        
        // Show confirmation
        showScreenshotNotification()
    }
    
    private func showScreenshotNotification() {
        let content = UNMutableNotificationContent()
        content.title = "litepaste"
        content.body = "截图已复制到剪贴板"
        content.sound = .default
        
        let request = UNNotificationRequest(identifier: "screenshot", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    // MARK: - Settings
    
    @objc private func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 320),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "litepaste 设置"
        window.center()
        window.contentView = NSHostingView(rootView: SettingsView())
        window.isReleasedWhenClosed = false
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
