//
//  AnnotationToolbarView.swift
//  litepaste
//

import AppKit

final class AnnotationToolbarView: NSView {
    private weak var engine: AnnotationEngine?
    private var buttons: [NSButton] = []
    
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?
    var onDone: (() -> Void)?
    
    init(frame: NSRect, engine: AnnotationEngine) {
        self.engine = engine
        super.init(frame: frame)
        self.wantsLayer = true
        self.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.95).cgColor
        self.layer?.cornerRadius = 8
        self.layer?.shadowColor = NSColor.black.cgColor
        self.layer?.shadowOffset = CGSize(width: 0, height: -2)
        self.layer?.shadowRadius = 6
        self.layer?.shadowOpacity = 0.2
        
        setupButtons()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupButtons() {
        let tools: [(String, AnnotationType, String)] = [
            ("rectangle", .rectangle, "矩形"),
            ("circle", .circle, "圆形"),
            ("line.diagonal", .line, "直线"),
            ("arrow.right", .arrow, "箭头"),
            ("pencil.tip", .freehand, "画笔"),
            ("textformat", .text, "文字"),
            ("number", .sequenceNumber, "序号"),
            ("square.dashed", .highlight, "高亮"),
            ("square.grid.3x3", .mosaic, "马赛克"),
        ]
        
        var xOffset: CGFloat = 10
        let buttonSize: CGFloat = 28
        let spacing: CGFloat = 4
        
        for (symbol, type, tooltip) in tools {
            let btn = NSButton(frame: NSRect(x: xOffset, y: 8, width: buttonSize, height: buttonSize))
            btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
            btn.toolTip = tooltip
            btn.bezelStyle = .smallSquare
            btn.isBordered = false
            btn.target = self
            btn.action = #selector(toolSelected(_:))
            btn.tag = tools.firstIndex(where: { $0.1 == type }) ?? 0
            addSubview(btn)
            buttons.append(btn)
            xOffset += buttonSize + spacing
        }
        
        // Separator
        xOffset += 8
        
        // Color picker button
        let colorBtn = NSButton(frame: NSRect(x: xOffset, y: 8, width: buttonSize, height: buttonSize))
        colorBtn.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: "颜色")
        colorBtn.toolTip = "颜色"
        colorBtn.bezelStyle = .smallSquare
        colorBtn.isBordered = false
        colorBtn.target = self
        colorBtn.action = #selector(pickColor)
        addSubview(colorBtn)
        xOffset += buttonSize + spacing
        
        // Undo/Redo
        let undoBtn = NSButton(frame: NSRect(x: xOffset, y: 8, width: buttonSize, height: buttonSize))
        undoBtn.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "撤销")
        undoBtn.toolTip = "撤销 (⌘Z)"
        undoBtn.bezelStyle = .smallSquare
        undoBtn.isBordered = false
        undoBtn.target = self
        undoBtn.action = #selector(undo)
        addSubview(undoBtn)
        xOffset += buttonSize + spacing
        
        let redoBtn = NSButton(frame: NSRect(x: xOffset, y: 8, width: buttonSize, height: buttonSize))
        redoBtn.image = NSImage(systemSymbolName: "arrow.uturn.forward", accessibilityDescription: "重做")
        redoBtn.toolTip = "重做 (⌘⇧Z)"
        redoBtn.bezelStyle = .smallSquare
        redoBtn.isBordered = false
        redoBtn.target = self
        redoBtn.action = #selector(redo)
        addSubview(redoBtn)
        xOffset += buttonSize + 16
        
        // Confirm button
        let confirmBtn = NSButton(frame: NSRect(x: xOffset, y: 6, width: 50, height: 24))
        confirmBtn.title = "完成"
        confirmBtn.bezelStyle = .rounded
        confirmBtn.target = self
        confirmBtn.action = #selector(confirm)
        confirmBtn.keyEquivalent = "\r"
        addSubview(confirmBtn)
        xOffset += 60
        
        // Cancel button
        let cancelBtn = NSButton(frame: NSRect(x: xOffset, y: 6, width: 50, height: 24))
        cancelBtn.title = "取消"
        cancelBtn.bezelStyle = .rounded
        cancelBtn.target = self
        cancelBtn.action = #selector(cancel)
        addSubview(cancelBtn)
    }
    
    @objc private func toolSelected(_ sender: NSButton) {
        let tools: [AnnotationType] = [
            .rectangle, .circle, .line, .arrow, .freehand, .text, .sequenceNumber, .highlight, .mosaic,
        ]
        guard sender.tag < tools.count else { return }
        
        // Highlight selected button
        for (i, btn) in buttons.enumerated() {
            btn.state = i == sender.tag ? .on : .off
        }
        
        engine?.selectTool(tools[sender.tag])
    }
    
    @objc private func pickColor() {
        let colorPanel = NSColorPanel.shared
        colorPanel.setTarget(self)
        colorPanel.setAction(#selector(colorChanged(_:)))
        colorPanel.orderFront(nil)
    }
    
    @objc private func colorChanged(_ sender: NSColorPanel) {
        engine?.setColor(sender.color)
    }
    
    @objc private func undo() {
        engine?.undo()
        (superview as? ScreenshotContentView)?.needsDisplay = true
    }
    
    @objc private func redo() {
        engine?.redo()
        (superview as? ScreenshotContentView)?.needsDisplay = true
    }
    
    @objc private func confirm() {
        onConfirm?()
    }
    
    @objc private func cancel() {
        onCancel?()
    }
}
