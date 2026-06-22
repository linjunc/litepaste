//
//  CaptureOverlayWindow.swift
//  litepaste
//

import AppKit
import SwiftUI

/// Full-screen overlay for region selection with annotation support
@MainActor
final class CaptureOverlayController: NSObject {
    
    private var windows: [NSWindow] = []
    private var overlayViews: [CaptureOverlayView] = []
    private var screenshotImage: NSImage?
    private var selectedRect: CGRect = .zero
    private var annotationVC: AnnotationViewController?
    
    var onCaptureComplete: ((NSImage) -> Void)?
    var onCancel: (() -> Void)?
    
    // MARK: - Show / Hide
    
    func show() async {
        // Request permission
        guard await ScreenCaptureManager.shared.checkPermission() else {
            // Open System Settings for screen recording permission
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        
        // Capture screen first
        screenshotImage = await ScreenCaptureManager.shared.captureAllDisplays()
        guard screenshotImage != nil else { return }
        
        // Hide cursor briefly for clean capture
        createOverlayWindows()
    }
    
    func hide() {
        removeOverlayWindows()
        screenshotImage = nil
        selectedRect = .zero
        annotationVC = nil
    }
    
    // MARK: - Create Overlay Windows
    
    private func createOverlayWindows() {
        removeOverlayWindows()
        
        for screen in NSScreen.screens {
            let overlayView = CaptureOverlayView(screen: screen)
            overlayView.screenshotImage = screenshotImage
            overlayView.onSelectionComplete = { [weak self] rect in
                self?.handleSelectionComplete(rect: rect)
            }
            overlayView.onCancel = { [weak self] in
                self?.handleCancel()
            }
            
            let window = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            
            window.level = .screenSaver
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.contentView = overlayView
            window.makeKeyAndOrderFront(nil)
            
            windows.append(window)
            overlayViews.append(overlayView)
        }
        
        // Make main screen's window key
        if let mainScreen = NSScreen.main {
            if let idx = NSScreen.screens.firstIndex(of: mainScreen),
               idx < windows.count {
                windows[idx].makeKey()
            }
        }
    }
    
    private func removeOverlayWindows() {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows.removeAll()
        overlayViews.removeAll()
    }
    
    // MARK: - Selection Complete
    
    private func handleSelectionComplete(rect: CGRect) {
        selectedRect = rect
        removeOverlayWindows()
        
        // Crop the selected area
        guard let fullImage = screenshotImage,
              let cgImage = fullImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            handleCancel()
            return
        }
        
        let fullHeight = CGFloat(cgImage.height)
        let flippedRect = CGRect(
            x: rect.origin.x,
            y: fullHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
        
        guard let cropped = cgImage.cropping(to: flippedRect) else {
            handleCancel()
            return
        }
        
        let croppedImage = NSImage(cgImage: cropped, size: rect.size)
        
        // Show annotation window with the cropped image
        showAnnotationWindow(with: croppedImage)
    }
    
    // MARK: - Annotation Window
    
    private func showAnnotationWindow(with image: NSImage) {
        let annotationVC = AnnotationViewController(image: image)
        annotationVC.onComplete = { [weak self] finalImage in
            self?.handleAnnotationComplete(finalImage)
        }
        annotationVC.onCancel = { [weak self] in
            self?.handleCancel()
        }
        self.annotationVC = annotationVC
        annotationVC.showWindow()
    }
    
    private func handleAnnotationComplete(_ image: NSImage) {
        hide()
        onCaptureComplete?(image)
    }
    
    private func handleCancel() {
        hide()
        onCancel?()
    }
}

// MARK: - Capture Overlay View (Selection Phase)

final class CaptureOverlayView: NSView {
    
    private let screen: NSScreen
    var screenshotImage: NSImage?
    var onSelectionComplete: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    
    private var isDragging = false
    private var startPoint: NSPoint = .zero
    private var currentPoint: NSPoint = .zero
    private var selectionRect: NSRect = .zero
    private var crosshairPoint: NSPoint?
    
    // Info overlay
    private var infoLabel: NSTextField!
    private var colorLabel: NSTextField!
    
    init(screen: NSScreen) {
        self.screen = screen
        super.init(frame: screen.frame)
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        fatalError()
    }
    
    private func setupUI() {
        wantsLayer = true
        
        // Size info label
        infoLabel = NSTextField(labelWithString: "")
        infoLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        infoLabel.textColor = .white
        infoLabel.backgroundColor = NSColor.black.withAlphaComponent(0.7)
        infoLabel.drawsBackground = true
        infoLabel.alignment = .center
        infoLabel.sizeToFit()
        infoLabel.frame.size.width = max(infoLabel.frame.size.width + 12, 100)
        infoLabel.frame.size.height += 6
        infoLabel.isHidden = true
        addSubview(infoLabel)
        
        // Color info label
        colorLabel = NSTextField(labelWithString: "")
        colorLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        colorLabel.textColor = .white
        colorLabel.backgroundColor = NSColor.black.withAlphaComponent(0.7)
        colorLabel.drawsBackground = true
        colorLabel.alignment = .center
        colorLabel.sizeToFit()
        colorLabel.frame.size.width = max(colorLabel.frame.size.width + 12, 120)
        colorLabel.frame.size.height += 4
        colorLabel.isHidden = true
        addSubview(colorLabel)
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        
        let frame = bounds
        
        // Draw dimmed overlay
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.4).cgColor)
        ctx.fill(frame)
        
        if isDragging {
            // Clear the selected area (show original screenshot)
            let selRect = selectionRect
            
            // Draw screenshot in the selected area
            if let image = screenshotImage,
               let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                // Clip to selection and draw full screenshot
                ctx.saveGState()
                ctx.clip(to: selRect)
                ctx.draw(cgImage, in: frame)
                ctx.restoreGState()
            }
            
            // Draw selection border
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(selRect)
            
            // Draw corner handles
            drawCornerHandles(selRect, in: ctx)
            
            // Draw dimension info
            let width = Int(selRect.width)
            let height = Int(selRect.height)
            let x = Int(selRect.origin.x)
            let y = Int(selRect.origin.y)
            infoLabel.stringValue = "\(width) × \(height)  @(\(x), \(y))"
            infoLabel.isHidden = false
            positionInfoLabel(near: selRect)
            
        } else if let cross = crosshairPoint {
            // Draw crosshair
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.6).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [4, 4])
            
            // Horizontal line
            ctx.move(to: CGPoint(x: 0, y: cross.y))
            ctx.addLine(to: CGPoint(x: frame.width, y: cross.y))
            ctx.strokePath()
            
            // Vertical line
            ctx.move(to: CGPoint(x: cross.x, y: 0))
            ctx.addLine(to: CGPoint(x: cross.x, y: frame.height))
            ctx.strokePath()
            
            ctx.setLineDash(phase: 0, lengths: [])
            
            // Show color at crosshair
            if let image = screenshotImage,
               let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let color = pixelColor(at: cross, from: cgImage)
                colorLabel.stringValue = color
                colorLabel.isHidden = false
                colorLabel.frame.origin = CGPoint(x: cross.x + 16, y: cross.y - 20)
                
                // Color swatch
                if let rgb = parseColorString(color) {
                    let swatchRect = NSRect(x: cross.x + 16, y: cross.y + 2, width: 14, height: 14)
                    ctx.setFillColor(NSColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1).cgColor)
                    ctx.fill(swatchRect)
                    ctx.setStrokeColor(NSColor.white.cgColor)
                    ctx.setLineWidth(1)
                    ctx.stroke(swatchRect)
                }
            }
            
            // Coordinate label
            infoLabel.stringValue = "(\(Int(cross.x)), \(Int(cross.y)))"
            infoLabel.isHidden = false
            infoLabel.frame.origin = CGPoint(x: cross.x + 16, y: cross.y + 20)
        } else {
            infoLabel.isHidden = true
            colorLabel.isHidden = true
        }
    }
    
    // MARK: - Mouse Events
    
    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        isDragging = true
        selectionRect = .zero
        needsDisplay = true
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        currentPoint = convert(event.locationInWindow, from: nil)
        selectionRect = rectFromPoints(startPoint, currentPoint)
        needsDisplay = true
    }
    
    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        currentPoint = convert(event.locationInWindow, from: nil)
        selectionRect = rectFromPoints(startPoint, currentPoint)
        isDragging = false
        
        // Minimum selection size
        if selectionRect.width < 5 || selectionRect.height < 5 {
            selectionRect = .zero
            needsDisplay = true
            return
        }
        
        // Convert to global coordinates
        let globalRect = convertToGlobal(selectionRect)
        onSelectionComplete?(globalRect)
    }
    
    override func mouseMoved(with event: NSEvent) {
        crosshairPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }
    
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // ESC
            onCancel?()
        }
    }
    
    // MARK: - Helpers
    
    private func rectFromPoints(_ p1: NSPoint, _ p2: NSPoint) -> NSRect {
        let x = min(p1.x, p2.x)
        let y = min(p1.y, p2.y)
        let w = abs(p2.x - p1.x)
        let h = abs(p2.y - p1.y)
        return NSRect(x: x, y: y, width: w, height: h)
    }
    
    private func convertToGlobal(_ rect: NSRect) -> CGRect {
        // Convert from window coordinates to global screen coordinates
        let screenFrame = screen.frame
        let globalOrigin = NSPoint(
            x: screenFrame.origin.x + rect.origin.x,
            y: screenFrame.origin.y + rect.origin.y
        )
        return CGRect(origin: globalOrigin, size: rect.size)
    }
    
    private func drawCornerHandles(_ rect: NSRect, in ctx: CGContext) {
        let handleSize: CGFloat = 6
        let halfHandle = handleSize / 2
        
        ctx.setFillColor(NSColor.systemBlue.cgColor)
        
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
        ]
        
        for corner in corners {
            ctx.fill(NSRect(
                x: corner.x - halfHandle,
                y: corner.y - halfHandle,
                width: handleSize,
                height: handleSize
            ))
        }
    }
    
    private func positionInfoLabel(near rect: NSRect) {
        let labelSize = infoLabel.frame.size
        var origin = NSPoint(x: rect.midX - labelSize.width / 2, y: rect.minY - labelSize.height - 6)
        
        // If too close to top, put below
        if origin.y < 4 {
            origin.y = rect.maxY + 6
        }
        
        infoLabel.frame.origin = origin
    }
    
    private func pixelColor(at point: NSPoint, from cgImage: CGImage) -> String {
        let x = Int(point.x)
        let y = Int(cgImage.height) - Int(point.y) // Flip Y
        
        guard x >= 0, x < cgImage.width, y >= 0, y < cgImage.height else { return "" }
        
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return "" }
        
        context.draw(cgImage, in: CGRect(x: -x, y: -y, width: cgImage.width, height: cgImage.height))
        
        guard let data = context.data else { return "" }
        let pointer = data.bindMemory(to: UInt8.self, capacity: 4)
        let r = Int(pointer[0])
        let g = Int(pointer[1])
        let b = Int(pointer[2])
        
        return String(format: "#%02X%02X%02X  RGB(%d, %d, %d)", r, g, b, r, g, b)
    }
    
    private func parseColorString(_ s: String) -> (CGFloat, CGFloat, CGFloat)? {
        // Parse "#RRGGBB"
        let hex = s.split(separator: " ").first ?? ""
        guard hex.hasPrefix("#"), hex.count == 7 else { return nil }
        
        let r = CGFloat(Int(hex.dropFirst().prefix(2), radix: 16) ?? 0) / 255
        let g = CGFloat(Int(hex.dropFirst(3).prefix(2), radix: 16) ?? 0) / 255
        let b = CGFloat(Int(hex.dropFirst(5).prefix(2), radix: 16) ?? 0) / 255
        
        return (r, g, b)
    }
}
