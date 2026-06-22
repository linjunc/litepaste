//
//  AnnotationViewController.swift
//  litepaste
//

import AppKit
import SwiftUI

/// Window for annotating a captured screenshot
@MainActor
final class AnnotationViewController {
    
    private var window: NSWindow?
    private var canvasView: AnnotationCanvasView?
    private let engine: AnnotationEngine
    private let originalImage: NSImage
    
    var onComplete: ((NSImage) -> Void)?
    var onCancel: (() -> Void)?
    
    init(image: NSImage) {
        self.originalImage = image
        self.engine = AnnotationEngine()
    }
    
    func showWindow() {
        let imageSize = originalImage.size
        
        // Limit window size to screen
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let maxWidth = screen.width - 40
        let maxHeight = screen.height - 100
        
        var windowSize = imageSize
        if windowSize.width > maxWidth {
            let ratio = maxWidth / windowSize.width
            windowSize.width = maxWidth
            windowSize.height *= ratio
        }
        if windowSize.height > maxHeight {
            let ratio = maxHeight / windowSize.height
            windowSize.height = maxHeight
            windowSize.width *= ratio
        }
        
        let canvasView = AnnotationCanvasView(
            image: originalImage,
            engine: engine
        )
        self.canvasView = canvasView
        
        // Create hosting view for SwiftUI toolbar + NSView canvas
        let container = AnnotationContainerView(
            canvasView: canvasView,
            engine: engine,
            onUndo: { [weak self] in self?.engine.undo() },
            onRedo: { [weak self] in self?.engine.redo() },
            onConfirm: { [weak self] in self?.confirmCapture() },
            onCancel: { [weak self] in self?.cancelCapture() }
        )
        
        let hostingView = NSHostingView(rootView: container)
        hostingView.frame = NSRect(origin: .zero, size: windowSize)
        hostingView.autoresizingMask = [.width, .height]
        
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.titled, .closable, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        
        window.title = "litepaste 标注"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        self.window = window
    }
    
    func closeWindow() {
        window?.orderOut(nil)
        window = nil
    }
    
    // MARK: - Actions
    
    private func confirmCapture() {
        let annotatedImage = engine.renderAnnotations(on: originalImage)
        let finalImage = addShadowAndRoundedCorners(annotatedImage)
        
        closeWindow()
        onComplete?(finalImage)
        
        // Auto-save to clipboard history
        if let tiffData = finalImage.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            ClipboardStore.shared.addItem(contentType: .image, text: "", imageData: pngData)
        }
    }
    
    private func cancelCapture() {
        closeWindow()
        onCancel?()
    }
    
    // MARK: - Rounded Corner + Shadow
    
    private func addShadowAndRoundedCorners(_ image: NSImage) -> NSImage {
        let padding: CGFloat = 20
        let cornerRadius: CGFloat = 8
        let shadowRadius: CGFloat = 16
        let shadowOffset: CGFloat = 4
        
        let resultWidth = image.size.width + padding * 2
        let resultHeight = image.size.height + padding * 2
        
        let result = NSImage(size: NSSize(width: resultWidth, height: resultHeight))
        result.lockFocus()
        
        guard let ctx = NSGraphicsContext.current?.cgContext else {
            result.unlockFocus()
            return image
        }
        
        // Shadow
        ctx.setShadow(offset: CGSize(width: 0, height: -shadowOffset),
                      blur: shadowRadius,
                      color: NSColor.black.withAlphaComponent(0.3).cgColor)
        
        // Rounded rect clip
        let imageRect = CGRect(x: padding, y: padding, width: image.size.width, height: image.size.height)
        let roundedPath = NSBezierPath(roundedRect: imageRect, xRadius: cornerRadius, yRadius: cornerRadius)
        roundedPath.addClip()
        
        // Draw image
        image.draw(in: imageRect)
        
        result.unlockFocus()
        return result
    }
}

// MARK: - SwiftUI Container

struct AnnotationContainerView: NSViewRepresentable {
    let canvasView: AnnotationCanvasView
    @ObservedObject var engine: AnnotationEngine
    
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onConfirm: () -> Void
    let onCancel: () -> Void
    
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        
        // Canvas
        canvasView.frame = container.bounds
        canvasView.autoresizingMask = [.width, .height]
        container.addSubview(canvasView)
        
        // Toolbar (floating at top)
        let toolbarHosting = NSHostingView(rootView: AnnotationToolbarView(
            engine: engine,
            onUndo: onUndo,
            onRedo: onRedo,
            onConfirm: onConfirm,
            onCancel: onCancel
        ))
        toolbarHosting.frame = NSRect(x: 0, y: 0, width: 600, height: 40)
        toolbarHosting.autoresizingMask = [.minXMargin, .maxXMargin]
        toolbarHosting.frame.origin.x = (container.bounds.width - 600) / 2
        container.addSubview(toolbarHosting)
        
        // Store reference
        toolbarHosting.identifier = NSUserInterfaceItemIdentifier("toolbar")
        
        return container
    }
    
    func updateNSView(_ nsView: NSView, context: Context) {
        // Update toolbar position
        if let toolbar = nsView.subviews.first(where: { $0.identifier?.rawValue == "toolbar" }) {
            toolbar.frame.origin.x = (nsView.bounds.width - toolbar.frame.width) / 2
        }
    }
}

// MARK: - Annotation Canvas (NSView for performance)

final class AnnotationCanvasView: NSView {
    
    private let image: NSImage
    private let engine: AnnotationEngine
    
    init(image: NSImage, engine: AnnotationEngine) {
        self.image = image
        self.engine = engine
        super.init(frame: .zero)
        
        engine.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.needsDisplay = true
            }
        }.store(in: &cancellables)
    }
    
    required init?(coder: NSCoder) { fatalError() }
    
    private var cancellables = Set<AnyCancellable>()
    private var textInputField: NSTextField?
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        
        // Background
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        
        // Draw original image centered
        let imageSize = image.size
        let viewSize = bounds.size
        let origin = CGPoint(
            x: (viewSize.width - imageSize.width) / 2,
            y: (viewSize.height - imageSize.height) / 2
        )
        let imageRect = CGRect(origin: origin, size: imageSize)
        
        // Checkerboard for transparency
        drawCheckerboard(in: imageRect)
        
        image.draw(in: imageRect)
        
        // Draw annotations
        ctx.saveGState()
        for element in engine.elements {
            var adjustedElement = element
            adjustedElement.rect = adjustedElement.rect.offsetBy(dx: origin.x, dy: origin.y)
            if !adjustedElement.points.isEmpty {
                adjustedElement.points = adjustedElement.points.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
            }
            engine.drawElement(adjustedElement, in: ctx)
        }
        
        // Draw current drawing element
        if let drawing = engine.drawingElement {
            var adjustedDrawing = drawing
            adjustedDrawing.rect = adjustedDrawing.rect.offsetBy(dx: origin.x, dy: origin.y)
            if !adjustedDrawing.points.isEmpty {
                adjustedDrawing.points = adjustedDrawing.points.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
            }
            engine.drawElement(adjustedDrawing, in: ctx)
        }
        
        ctx.restoreGState()
    }
    
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let imageOrigin = imageOrigin
        
        // Convert to image-relative coordinates
        let relativePoint = CGPoint(x: point.x - imageOrigin.x, y: point.y - imageOrigin.y)
        
        if engine.currentTool == .text {
            engine.beginDrawing(at: relativePoint)
            showTextInput(at: point)
            return
        }
        
        engine.beginDrawing(at: relativePoint)
        needsDisplay = true
    }
    
    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let relativePoint = CGPoint(x: point.x - imageOrigin.x, y: point.y - imageOrigin.y)
        engine.continueDrawing(to: relativePoint)
        needsDisplay = true
    }
    
    override func mouseUp(with event: NSEvent) {
        engine.endDrawing()
        needsDisplay = true
    }
    
    override func keyDown(with event: NSEvent) {
        // Cmd+Z undo, Cmd+Shift+Z redo
        if event.modifierFlags.contains(.command) && !event.modifierFlags.contains(.shift) {
            if event.keyCode == 6 { // Z
                engine.undo()
                needsDisplay = true
            }
        }
        if event.modifierFlags.contains(.command) && event.modifierFlags.contains(.shift) {
            if event.keyCode == 6 { // Z
                engine.redo()
                needsDisplay = true
            }
        }
        
        // ESC to cancel
        if event.keyCode == 53 {
            engine.clearAll()
            needsDisplay = true
        }
    }
    
    // MARK: - Text Input
    
    private func showTextInput(at point: NSPoint) {
        removeTextInput()
        
        let textField = NSTextField()
        textField.frame = NSRect(origin: point, size: CGSize(width: 200, height: 28))
        textField.font = NSFont.systemFont(ofSize: engine.currentFontSize, weight: .semibold)
        textField.textColor = engine.currentColor
        textField.isBordered = false
        textField.drawsBackground = true
        textField.backgroundColor = NSColor.black.withAlphaComponent(0.3)
        textField.placeholderString = "输入文字…"
        textField.focusRingType = .none
        textField.delegate = self
        textField.sizeToFit()
        
        addSubview(textField)
        window?.makeFirstResponder(textField)
        textInputField = textField
    }
    
    private func removeTextInput() {
        textInputField?.removeFromSuperview()
        textInputField = nil
    }
    
    // MARK: - Helpers
    
    private var imageOrigin: CGPoint {
        CGPoint(
            x: (bounds.width - image.size.width) / 2,
            y: (bounds.height - image.size.height) / 2
        )
    }
    
    private func drawCheckerboard(in rect: CGRect) {
        let size: CGFloat = 8
        let cols = Int(ceil(rect.width / size))
        let rows = Int(ceil(rect.height / size))
        
        for row in 0..<rows {
            for col in 0..<cols {
                let isLight = (row + col) % 2 == 0
                let color: NSColor = isLight ? NSColor(white: 0.9, alpha: 1) : NSColor(white: 0.8, alpha: 1)
                color.setFill()
                let blockRect = CGRect(
                    x: rect.origin.x + CGFloat(col) * size,
                    y: rect.origin.y + CGFloat(row) * size,
                    width: min(size, rect.maxX - (rect.origin.x + CGFloat(col) * size)),
                    height: min(size, rect.maxY - (rect.origin.y + CGFloat(row) * size))
                )
                blockRect.fill()
            }
        }
    }
}

// MARK: - NSTextFieldDelegate

extension AnnotationCanvasView: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let textField = textInputField, let text = textField.stringValue as String?, !text.isEmpty else {
            removeTextInput()
            return
        }
        
        // Update the last text element
        if let lastElement = engine.elements.last, lastElement.tool == .text {
            if let index = engine.elements.firstIndex(where: { $0.id == lastElement.id }) {
                engine.elements[index].text = text
            }
        }
        
        removeTextInput()
        needsDisplay = true
    }
    
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            removeTextInput()
            return true
        }
        return false
    }
}

// MARK: - Combine import

import Combine
