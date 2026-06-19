//
//  ScreenCaptureManager.swift
//  litepaste
//

import AppKit
import ScreenCaptureKit
import Combine

/// Manages the screenshot capture flow — full-screen overlay, selection, capture
@MainActor
final class ScreenCaptureManager: NSObject, ObservableObject {
    static let shared = ScreenCaptureManager()
    
    private var overlayWindow: ScreenshotOverlayWindow?
    private var isCapturing = false
    
    private override init() {
        super.init()
    }
    
    // MARK: - Permission
    
    func requestPermissionIfNeeded() {
        Task {
            do {
                // Trigger permission dialog using latest API
                let _ = try await SCShareableContent.current
            } catch {
                print("[ScreenCapture] Permission error: \(error)")
            }
        }
    }
    
    // MARK: - Capture Flow
    
    func startCapture() {
        guard !isCapturing else { return }
        isCapturing = true
        
        // Hide our own windows
        hideAppWindows()
        
        // Capture the full screen
        Task {
            await captureFullScreen()
        }
    }
    
    private func captureFullScreen() async {
        guard let mainDisplay = NSScreen.main else {
            isCapturing = false
            return
        }
        
        let frame = mainDisplay.frame
        let scaleFactor = mainDisplay.backingScaleFactor
        
        // Use ScreenCaptureKit to capture the display
        do {
            let content = try await SCShareableContent.current
            guard let display = content.displays.first else {
                isCapturing = false
                return
            }
            
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(frame.width * scaleFactor)
            config.height = Int(frame.height * scaleFactor)
            config.scalesToFit = false
            config.capturesAudio = false
            
            let cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
            
            let screenshotImage = NSImage(cgImage: cgImage, size: frame.size)
            
            await MainActor.run {
                showOverlayWindow(
                    image: screenshotImage,
                    frame: frame,
                    scaleFactor: scaleFactor
                )
            }
        } catch {
            print("[ScreenCapture] Capture error: \(error)")
            isCapturing = false
        }
    }
    
    private func showOverlayWindow(image: NSImage, frame: NSRect, scaleFactor: CGFloat) {
        overlayWindow = ScreenshotOverlayWindow(
            contentRect: frame,
            screenshotImage: image,
            scaleFactor: scaleFactor
        )
        overlayWindow?.onCaptureComplete = { [weak self] capturedImage in
            self?.handleCaptureComplete(capturedImage)
        }
        overlayWindow?.onCancel = { [weak self] in
            self?.dismissOverlay()
        }
        overlayWindow?.makeKeyAndOrderFront(nil)
    }
    
    func dismissOverlay() {
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        isCapturing = false
    }
    
    private func hideAppWindows() {
        for window in NSApp.windows {
            if window.isVisible {
                window.orderOut(nil)
            }
        }
    }
    
    private func handleCaptureComplete(_ image: NSImage) {
        dismissOverlay()
        
        // Copy to clipboard
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(image.tiffRepresentation, forType: .tiff)
        
        // Add to clipboard history
        if let tiffData = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            ClipboardStore.shared.addItem(contentType: .image, text: "", imageData: pngData)
        }
    }
}

// MARK: - Screenshot Overlay Window

final class ScreenshotOverlayWindow: NSWindow {
    private let screenshotImage: NSImage
    private let scaleFactor: CGFloat
    
    var onCaptureComplete: ((NSImage) -> Void)?
    var onCancel: (() -> Void)?
    
    init(contentRect: NSRect, screenshotImage: NSImage, scaleFactor: CGFloat) {
        self.screenshotImage = screenshotImage
        self.scaleFactor = scaleFactor
        
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        
        self.level = .screenSaver
        self.isOpaque = true
        self.backgroundColor = .clear
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.hasShadow = false
        
        setupContent()
    }
    
    private func setupContent() {
        let windowFrame = self.frame
        let contentView = ScreenshotContentView(
            frame: NSRect(origin: .zero, size: windowFrame.size),
            screenshotImage: screenshotImage,
            scaleFactor: scaleFactor
        )
        contentView.onCaptureComplete = { [weak self] image in
            self?.onCaptureComplete?(image)
        }
        contentView.onCancel = { [weak self] in
            self?.onCancel?()
        }
        self.contentView = contentView
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Screenshot Content View

final class ScreenshotContentView: NSView {
    private let screenshotImage: NSImage
    private let scaleFactor: CGFloat
    
    // Selection state
    private var selectionRect: NSRect = .zero
    private var isSelecting = false
    private var startPoint: NSPoint = .zero
    private var currentPoint: NSPoint = .zero
    
    // Magnifier
    private var magnifierWindow: NSWindow?
    private var magnifierView: MagnifierView?
    
    // Info label
    private var infoLabel: NSTextField!
    
    // Toolbar
    private var toolbarView: AnnotationToolbarView?
    private var isAnnotationMode = false
    
    // Annotation engine
    private var annotationEngine: AnnotationEngine!
    
    var onCaptureComplete: ((NSImage) -> Void)?
    var onCancel: (() -> Void)?
    
    init(frame: NSRect, screenshotImage: NSImage, scaleFactor: CGFloat) {
        self.screenshotImage = screenshotImage
        self.scaleFactor = scaleFactor
        super.init(frame: frame)
        self.wantsLayer = true
        
        setupInfoLabel()
        setupAnnotationEngine()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupInfoLabel() {
        infoLabel = NSTextField(labelWithString: "")
        infoLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        infoLabel.textColor = .white
        infoLabel.drawsBackground = true
        infoLabel.backgroundColor = NSColor.black.withAlphaComponent(0.7)
        infoLabel.isBezeled = false
        infoLabel.isEditable = false
        infoLabel.alignment = .center
        infoLabel.isHidden = true
        infoLabel.sizeToFit()
        addSubview(infoLabel)
    }
    
    private func setupAnnotationEngine() {
        annotationEngine = AnnotationEngine()
        annotationEngine.view = self
    }
    
    // MARK: - Drawing
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        
        // Draw screenshot dimmed
        context.saveGState()
        context.setFillColor(NSColor.black.withAlphaComponent(0.5).cgColor)
        context.fill(bounds)
        context.restoreGState()
        
        // Draw selection highlight
        if selectionRect.width > 0 && selectionRect.height > 0 {
            // Clear the selection area to show original image
            context.saveGState()
            context.setBlendMode(.clear)
            context.fill(selectionRect)
            context.restoreGState()
            
            // Draw screenshot image in selection area
            if let cgImage = screenshotImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let sourceRect = NSRect(
                    x: selectionRect.minX * scaleFactor,
                    y: selectionRect.minY * scaleFactor,
                    width: selectionRect.width * scaleFactor,
                    height: selectionRect.height * scaleFactor
                )
                
                context.saveGState()
                if let croppedImage = cgImage.cropping(to: sourceRect) {
                    context.draw(croppedImage, in: selectionRect)
                }
                context.restoreGState()
            }
            
            // Draw selection border
            context.saveGState()
            context.setStrokeColor(NSColor.systemBlue.cgColor)
            context.setLineWidth(1.5)
            context.stroke(selectionRect)
            
            // Draw corner handles
            let handleSize: CGFloat = 6
            context.setFillColor(NSColor.white.cgColor)
            for corner in corners(of: selectionRect) {
                let handleRect = NSRect(
                    x: corner.x - handleSize / 2,
                    y: corner.y - handleSize / 2,
                    width: handleSize,
                    height: handleSize
                )
                context.fillEllipse(in: handleRect)
            }
            context.restoreGState()
            
            // Draw crosshair
            context.saveGState()
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.3).cgColor)
            context.setLineWidth(0.5)
            // Vertical
            context.move(to: CGPoint(x: currentPoint.x, y: 0))
            context.addLine(to: CGPoint(x: currentPoint.x, y: bounds.height))
            // Horizontal
            context.move(to: CGPoint(x: 0, y: currentPoint.y))
            context.addLine(to: CGPoint(x: bounds.width, y: currentPoint.y))
            context.strokePath()
            context.restoreGState()
        }
        
        // Draw annotation layer in annotation mode
        if isAnnotationMode {
            annotationEngine.drawAnnotations(in: context, viewBounds: bounds)
        }
    }
    
    private func corners(of rect: NSRect) -> [NSPoint] {
        [
            NSPoint(x: rect.minX, y: rect.minY),
            NSPoint(x: rect.maxX, y: rect.minY),
            NSPoint(x: rect.minX, y: rect.maxY),
            NSPoint(x: rect.maxX, y: rect.maxY),
        ]
    }
    
    // MARK: - Mouse Events
    
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        
        if isAnnotationMode {
            annotationEngine.mouseDown(at: point, with: event)
            return
        }
        
        startPoint = point
        isSelecting = true
        infoLabel.isHidden = false
        updateMagnifier(at: point)
    }
    
    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        currentPoint = point
        
        if isAnnotationMode {
            annotationEngine.mouseDragged(at: point, with: event)
            needsDisplay = true
            return
        }
        
        guard isSelecting else { return }
        
        let x = min(startPoint.x, point.x)
        let y = min(startPoint.y, point.y)
        let w = abs(point.x - startPoint.x)
        let h = abs(point.y - startPoint.y)
        
        selectionRect = NSRect(x: x, y: y, width: w, height: h)
        
        // Update info label
        updateInfoLabel(for: selectionRect)
        updateMagnifier(at: point)
        
        needsDisplay = true
    }
    
    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        
        if isAnnotationMode {
            annotationEngine.mouseUp(at: point, with: event)
            needsDisplay = true
            return
        }
        
        isSelecting = false
        dismissMagnifier()
        
        // If selection is too small, treat as cancel
        if selectionRect.width < 5 || selectionRect.height < 5 {
            onCancel?()
            return
        }
        
        // Show toolbar
        showAnnotationToolbar()
    }
    
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        currentPoint = point
        
        if isAnnotationMode {
            annotationEngine.mouseMoved(at: point)
            needsDisplay = true
            return
        }
        
        updateMagnifier(at: point)
        needsDisplay = true
    }
    
    override func rightMouseDown(with event: NSEvent) {
        if isAnnotationMode {
            onCancel?()
        } else {
            // Cancel selection
            selectionRect = .zero
            isSelecting = false
            dismissMagnifier()
            infoLabel.isHidden = true
            needsDisplay = true
        }
    }
    
    // MARK: - Keyboard Events
    
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            if isAnnotationMode {
                exitAnnotationMode()
            } else {
                onCancel?()
            }
        } else if event.keyCode == 36 { // Return - confirm
            if isAnnotationMode {
                confirmCapture()
            } else if selectionRect.width > 0 {
                confirmCapture()
            }
        } else if event.keyCode == 51 || event.keyCode == 117 { // Delete/Backspace
            if isAnnotationMode {
                annotationEngine.deleteSelected()
                needsDisplay = true
            }
        } else if event.keyCode == 6 && event.modifierFlags.contains(.command) { // Cmd+Z - undo
            if isAnnotationMode {
                annotationEngine.undo()
                needsDisplay = true
            }
        } else if event.keyCode == 15 && event.modifierFlags.contains(.command) && event.modifierFlags.contains(.shift) { // Cmd+Shift+Z - redo
            if isAnnotationMode {
                annotationEngine.redo()
                needsDisplay = true
            }
        } else if isAnnotationMode {
            annotationEngine.handleKeyEvent(event)
            needsDisplay = true
        }
    }
    
    override var acceptsFirstResponder: Bool { true }
    
    // MARK: - Info Label
    
    private func updateInfoLabel(for rect: NSRect) {
        let w = Int(rect.width * scaleFactor)
        let h = Int(rect.height * scaleFactor)
        let x = Int(rect.minX * scaleFactor)
        let y = Int(rect.minY * scaleFactor)
        infoLabel.stringValue = "\(w) × \(h)   (\(x), \(y))"
        infoLabel.sizeToFit()
        
        // Position above or below selection
        let labelX = rect.midX - infoLabel.frame.width / 2
        let labelY: CGFloat = rect.minY > 40 ? rect.minY - 24 : rect.maxY + 4
        infoLabel.frame.origin = NSPoint(
            x: max(0, min(labelX, bounds.width - infoLabel.frame.width)),
            y: labelY
        )
    }
    
    // MARK: - Magnifier
    
    private func updateMagnifier(at point: NSPoint) {
        if magnifierWindow == nil {
            magnifierWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 120, height: 120),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            magnifierWindow?.level = .screenSaver
            magnifierWindow?.isOpaque = false
            magnifierWindow?.backgroundColor = .clear
            magnifierWindow?.hasShadow = true
            
            magnifierView = MagnifierView(
                frame: NSRect(x: 0, y: 0, width: 120, height: 120),
                screenshotImage: screenshotImage
            )
            magnifierWindow?.contentView = magnifierView
        }
        
        // Position magnifier near cursor but not covering it
        let screenPoint = convert(point, to: nil)
        let windowPoint: NSPoint = {
            if let window = window {
                return window.convertToScreen(NSRect(origin: point, size: .zero)).origin
            }
            return screenPoint
        }()
        let magX = windowPoint.x + 20
        let magY = windowPoint.y - 140
        magnifierWindow?.setFrameOrigin(NSPoint(x: magX, y: magY))
        magnifierWindow?.orderFront(nil)
        
        // Update magnifier content
        magnifierView?.updateFocusPoint(point, scaleFactor: scaleFactor)
    }
    
    private func dismissMagnifier() {
        magnifierWindow?.orderOut(nil)
        magnifierWindow = nil
        magnifierView = nil
    }
    
    // MARK: - Annotation Toolbar
    
    private func showAnnotationToolbar() {
        isAnnotationMode = true
        infoLabel.isHidden = true
        
        toolbarView = AnnotationToolbarView(
            frame: NSRect(x: 0, y: 0, width: 500, height: 44),
            engine: annotationEngine
        )
        toolbarView?.onConfirm = { [weak self] in
            self?.confirmCapture()
        }
        toolbarView?.onCancel = { [weak self] in
            self?.onCancel?()
        }
        toolbarView?.onDone = { [weak self] in
            self?.exitAnnotationMode()
        }
        
        // Position toolbar above selection or at top
        let toolbarY: CGFloat = selectionRect.minY > 80
            ? selectionRect.minY - 52
            : selectionRect.maxY + 8
        let toolbarX = max(0, selectionRect.midX - 250)
        
        if let toolbar = toolbarView {
            toolbar.frame.origin = NSPoint(x: toolbarX, y: toolbarY)
            addSubview(toolbar)
        }
        
        needsDisplay = true
        window?.makeFirstResponder(self)
    }
    
    private func exitAnnotationMode() {
        isAnnotationMode = false
        toolbarView?.removeFromSuperview()
        toolbarView = nil
        needsDisplay = true
    }
    
    private func confirmCapture() {
        guard selectionRect.width > 0 && selectionRect.height > 0 else { return }
        
        // Create the final image with annotations
        let finalImage = renderFinalImage()
        
        // Save annotation state for reuse
        annotationEngine.saveAnnotationState()
        
        onCaptureComplete?(finalImage)
    }
    
    private func renderFinalImage() -> NSImage {
        let rect = selectionRect
        
        // Use high-resolution rendering
        let scale = scaleFactor
        let imageRect = NSRect(x: 0, y: 0, width: rect.width * scale, height: rect.height * scale)
        
        let finalImage = NSImage(size: imageRect.size)
        finalImage.lockFocus()
        
        // Draw cropped screenshot
        if let cgImage = screenshotImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let sourceRect = NSRect(
                x: rect.minX * scale,
                y: rect.minY * scale,
                width: rect.width * scale,
                height: rect.height * scale
            )
            if let cropped = cgImage.cropping(to: sourceRect) {
                NSGraphicsContext.current?.cgContext.draw(cropped, in: imageRect)
            }
        }
        
        // Draw annotations scaled to the selection
        let transform = NSAffineTransform()
        transform.translateX(by: -rect.minX, yBy: -rect.minY)
        transform.scale(by: scale)
        transform.concat()
        
        if let context = NSGraphicsContext.current?.cgContext {
            annotationEngine.drawAnnotations(in: context, viewBounds: bounds)
        }
        
        finalImage.unlockFocus()
        return finalImage
    }
    
    // MARK: - Tracking
    
    override func updateTrackingAreas() {
        trackingAreas.forEach { removeTrackingArea($0) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }
}

// MARK: - Magnifier View

final class MagnifierView: NSView {
    private let screenshotImage: NSImage
    private var focusPoint: NSPoint = .zero
    private var scaleFactor: CGFloat = 2.0
    
    init(frame: NSRect, screenshotImage: NSImage) {
        self.screenshotImage = screenshotImage
        super.init(frame: frame)
        self.wantsLayer = true
        self.layer?.cornerRadius = 60
        self.layer?.masksToBounds = true
        self.layer?.borderWidth = 2
        self.layer?.borderColor = NSColor.systemBlue.cgColor
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func updateFocusPoint(_ point: NSPoint, scaleFactor: CGFloat) {
        self.focusPoint = point
        self.scaleFactor = scaleFactor
        needsDisplay = true
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        guard let context = NSGraphicsContext.current?.cgContext,
              let cgImage = screenshotImage.cgImage(
                forProposedRect: nil, context: nil, hints: nil
              ) else { return }
        
        let magScale: CGFloat = 6.0
        let halfSize: CGFloat = bounds.width / 2 / magScale
        
        let sourceRect = CGRect(
            x: focusPoint.x * scaleFactor - halfSize,
            y: focusPoint.y * scaleFactor - halfSize,
            width: halfSize * 2,
            height: halfSize * 2
        )
        
        guard let cropped = cgImage.cropping(to: sourceRect) else { return }
        
        context.saveGState()
        context.draw(cropped, in: bounds)
        
        // Crosshair
        context.setStrokeColor(NSColor.systemBlue.withAlphaComponent(0.8).cgColor)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: bounds.midX, y: 0))
        context.addLine(to: CGPoint(x: bounds.midX, y: bounds.height))
        context.move(to: CGPoint(x: 0, y: bounds.midY))
        context.addLine(to: CGPoint(x: bounds.width, y: bounds.midY))
        context.strokePath()
        
        // RGB value at center
        let pixelX = Int(focusPoint.x * scaleFactor)
        let pixelY = Int(focusPoint.y * scaleFactor)
        if let rgb = getPixelColor(at: CGPoint(x: pixelX, y: pixelY), from: cgImage) {
            let rgbStr = String(
                format: "RGB(%d,%d,%d)", Int(rgb.r * 255), Int(rgb.g * 255), Int(rgb.b * 255)
            )
            let hexStr = String(
                format: "#%02X%02X%02X", Int(rgb.r * 255), Int(rgb.g * 255), Int(rgb.b * 255)
            )
            
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold),
                .foregroundColor: NSColor.white,
            ]
            
            let bgRect1 = NSRect(x: 4, y: bounds.height - 36, width: bounds.width - 8, height: 14)
            context.setFillColor(NSColor.black.withAlphaComponent(0.7).cgColor)
            context.fill(bgRect1)
            (rgbStr as NSString).draw(at: NSPoint(x: 8, y: bounds.height - 34), withAttributes: attrs)
            
            let bgRect2 = NSRect(x: 4, y: bounds.height - 50, width: bounds.width - 8, height: 14)
            context.setFillColor(NSColor.black.withAlphaComponent(0.7).cgColor)
            context.fill(bgRect2)
            (hexStr as NSString).draw(at: NSPoint(x: 8, y: bounds.height - 48), withAttributes: attrs)
            
            // Color swatch
            context.setFillColor(
                CGColor(red: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: 1)
            )
            context.fill(CGRect(x: bounds.width - 20, y: bounds.height - 50, width: 12, height: 12))
        }
        
        context.restoreGState()
    }
    
    private func getPixelColor(at point: CGPoint, from image: CGImage) -> (r: Double, g: Double, b: Double)? {
        guard let dataProvider = image.dataProvider,
              let data = dataProvider.data else { return nil }
        
        let pixelData = CFDataGetBytePtr(data)
        let bytesPerPixel = image.bitsPerPixel / 8
        let bytesPerRow = image.bytesPerRow
        
        let px = Int(point.x)
        let py = Int(point.y)
        
        guard px >= 0, px < image.width, py >= 0, py < image.height else { return nil }
        
        let pixelIndex = py * bytesPerRow + px * bytesPerPixel
        
        guard pixelIndex + 2 < CFDataGetLength(data) else { return nil }
        
        return (
            r: Double(pixelData?[pixelIndex] ?? 0) / 255.0,
            g: Double(pixelData?[pixelIndex + 1] ?? 0) / 255.0,
            b: Double(pixelData?[pixelIndex + 2] ?? 0) / 255.0
        )
    }
}
