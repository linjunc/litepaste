//
//  AppDelegate.swift
//  litepaste
//

import SwiftUI
import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var settingsWindow: NSWindow?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide dock icon - menu bar only
        NSApp.setActivationPolicy(.accessory)
        
        setupStatusBar()
        setupHotkeys()
        
        // Request screen recording permission early
        ScreenCaptureManager.shared.requestPermissionIfNeeded()
    }
    
    // MARK: - Status Bar
    
    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "scissors",
                accessibilityDescription: "litepaste"
            )
            button.action = #selector(togglePopover)
            button.target = self
        }
        
        // Build menu for right-click
        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(title: "截图 (⌘⇧A)", action: #selector(captureScreenshot), keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "剪贴板历史 (⌘⇧V)", action: #selector(showClipboardHistory), keyEquivalent: "")
        )
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "设置", action: #selector(openSettings), keyEquivalent: ",")
        )
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q")
        )
        statusItem.menu = menu
    }
    
    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        
        if let popover = popover, popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover(relativeTo: button)
        }
    }
    
    private func showPopover(relativeTo view: NSView) {
        popover = NSPopover()
        popover.contentSize = NSSize(width: 320, height: 480)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: ClipboardHistoryView()
        )
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
    
    // MARK: - Actions
    
    @objc private func captureScreenshot() {
        ScreenCaptureManager.shared.startCapture()
    }
    
    @objc private func showClipboardHistory() {
        guard let button = statusItem.button else { return }
        if let existingPopover = popover, existingPopover.isShown {
            existingPopover.performClose(nil)
        } else {
            showPopover(relativeTo: button)
        }
    }
    
    @objc private func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 400),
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
    
    // Public helpers for HotkeyManager
    func showClipboardPanel() {
        guard let button = statusItem.button else { return }
        if let existingPopover = popover, existingPopover.isShown {
            existingPopover.performClose(nil)
        } else {
            showPopover(relativeTo: button)
        }
    }
    
    func closePopover() {
        popover?.performClose(nil)
    }
    
    // MARK: - Hotkeys
    
    private func setupHotkeys() {
        HotkeyManager.shared.registerScreenshotHotkey()
        HotkeyManager.shared.registerClipboardHotkey()
    }
}
