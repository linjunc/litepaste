//
//  ClipboardPanelController.swift
//  litepaste
//

import AppKit
import SwiftUI

/// A bottom drawer-style panel for clipboard history
@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    
    private var panel: NSPanel?
    private var hostingView: NSHostingView<ClipboardHistoryView>?
    private var localEventMonitor: Any?
    private var globalClickMonitor: Any?
    
    var isVisible: Bool {
        panel?.isVisible ?? false
    }
    
    func show() {
        if panel == nil {
            createPanel()
        }
        
        guard let panel = panel else { return }
        let panelRef = panel
        
        positionPanel()
        
        panelRef.alphaValue = 0
        panelRef.setFrameOrigin(NSPoint(x: panelRef.frame.origin.x, y: panelRef.frame.origin.y - 24))
        panelRef.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        installEventMonitors()
        
        // Slide up + fade in
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panelRef.animator().alphaValue = 1.0
            panelRef.animator().setFrameOrigin(NSPoint(x: panelRef.frame.origin.x, y: panelRef.frame.origin.y + 24))
        }
    }
    
    func hide() {
        guard let panel = panel else { return }
        let panelRef = panel
        removeEventMonitors()
        
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panelRef.animator().alphaValue = 0
            panelRef.animator().setFrameOrigin(NSPoint(x: panelRef.frame.origin.x, y: panelRef.frame.origin.y - 24))
        } completionHandler: {
            panelRef.orderOut(nil)
        }
    }
    
    // MARK: - Panel Creation
    
    private func createPanel() {
        let panelHeight: CGFloat = 280
        
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: panelHeight),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = false
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        
        // Content view with SwiftUI
        let contentView = ClipboardHistoryView(onClose: { [weak self] in
            self?.hide()
        })
        let hostingView = NSHostingView(rootView: contentView)
        hostingView.frame = NSRect(origin: .zero, size: NSSize(width: 920, height: panelHeight))
        hostingView.autoresizingMask = [.width, .height]
        
        panel.contentView = hostingView
        self.hostingView = hostingView
        self.panel = panel
    }
    
    // MARK: - Positioning
    
    private func positionPanel() {
        guard let panel = panel, let screen = NSScreen.main else { return }
        
        let screenFrame = screen.visibleFrame
        let panelSize = panel.frame.size
        let originX = max(screenFrame.minX + 16, screenFrame.midX - panelSize.width / 2)
        let originY = screenFrame.minY + 18
        let clampedX = min(originX, screenFrame.maxX - panelSize.width - 16)
        
        panel.setFrame(NSRect(x: clampedX, y: originY, width: panelSize.width, height: panelSize.height), display: false)
    }
    
    // MARK: - Event Monitors
    
    private func installEventMonitors() {
        removeEventMonitors()
        
        // ESC to close
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // ESC
                self?.hide()
                return nil
            }
            
            if event.keyCode == 123 || event.keyCode == 124 {
                NotificationCenter.default.post(
                    name: .clipboardPanelArrowKey,
                    object: nil,
                    userInfo: ["direction": event.keyCode == 123 ? "left" : "right"]
                )
                return nil
            }
            return event
        }
        
        // Click outside to close
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let panel = self.panel else { return }
                if !panel.isKeyWindow && panel.isVisible {
                    self.hide()
                }
            }
        }
    }
    
    private func removeEventMonitors() {
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
            localEventMonitor = nil
        }
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }
    
    // MARK: - NSWindowDelegate
    
    nonisolated func windowDidResignKey(_ notification: Notification) {
        Task { @MainActor in
            guard let panel = self.panel else { return }
            let panelRef = panel
            if !panelRef.isKeyWindow && panelRef.isVisible {
                // Small delay to avoid conflicts with other interactions
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak panelRef] in
                    guard let self = self, let panelRef = panelRef else { return }
                    if !panelRef.isKeyWindow && panelRef.isVisible {
                        self.hide()
                    }
                }
            }
        }
    }
    
    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            self.removeEventMonitors()
        }
    }
    
    deinit {
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

extension Notification.Name {
    static let clipboardPanelArrowKey = Notification.Name("clipboardPanelArrowKey")
}
