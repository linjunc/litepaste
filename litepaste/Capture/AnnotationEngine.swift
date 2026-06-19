//
//  AnnotationEngine.swift
//  litepaste
//

import AppKit
import Combine

// MARK: - Annotation Types

enum AnnotationType: String, Codable {
    case rectangle
    case circle
    case line
    case arrow
    case freehand
    case text
    case highlight
    case mosaic
    case sequenceNumber
}

// MARK: - Annotation Element Model

struct AnnotationElement: Identifiable, Codable {
    let id: UUID
    var type: AnnotationType
    var startPoint: CGPoint
    var endPoint: CGPoint
    var colorRed: CGFloat
    var colorGreen: CGFloat
    var colorBlue: CGFloat
    var colorAlpha: CGFloat
    var lineWidth: CGFloat
    var fontSize: CGFloat
    var text: String
    var sequenceNumber: Int
    
    var color: NSColor {
        NSColor(red: colorRed, green: colorGreen, blue: colorBlue, alpha: colorAlpha)
    }
    
    init(
        type: AnnotationType,
        startPoint: CGPoint,
        endPoint: CGPoint,
        color: NSColor,
        lineWidth: CGFloat = 3,
        fontSize: CGFloat = 18,
        text: String = "",
        sequenceNumber: Int = 0
    ) {
        self.id = UUID()
        self.type = type
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.colorRed = color.redComponent
        self.colorGreen = color.greenComponent
        self.colorBlue = color.blueComponent
        self.colorAlpha = color.alphaComponent
        self.lineWidth = lineWidth
        self.fontSize = fontSize
        self.text = text
        self.sequenceNumber = sequenceNumber
    }
    
    var rect: NSRect {
        let x = min(startPoint.x, endPoint.x)
        let y = min(startPoint.y, endPoint.y)
        let w = abs(endPoint.x - startPoint.x)
        let h = abs(endPoint.y - startPoint.y)
        return NSRect(x: x, y: y, width: w, height: h)
    }
}

// MARK: - Annotation Engine

@MainActor
final class AnnotationEngine: NSObject, ObservableObject {
    weak var view: NSView?
    
    private(set) var elements: [AnnotationElement] = []
    private var undoStack: [[AnnotationElement]] = []
    private var redoStack: [[AnnotationElement]] = []
    
    private var currentTool: AnnotationType = .rectangle
    private var currentColor: NSColor = .red
    private var currentLineWidth: CGFloat = 3
    private var currentFontSize: CGFloat = 18
    private var sequenceCounter: Int = 0
    
    private var isDrawing = false
    private var currentElement: AnnotationElement?
    private var selectedElementID: UUID?
    
    // Freehand
    private var freehandPoints: [CGPoint] = []
    
    // Saved state for reuse
    private static var savedElements: [AnnotationElement] = []
    private static var savedSequenceCounter: Int = 0
    
    override init() {
        self.currentColor = AppSettings.shared.currentAnnotationColor
        self.currentLineWidth = AppSettings.shared.lineWidth
        self.currentFontSize = AppSettings.shared.fontSize
        
        // Restore saved annotations
        self.elements = Self.savedElements
        self.sequenceCounter = Self.savedSequenceCounter
        
        super.init()
    }
    
    // MARK: - Tool Selection
    
    func selectTool(_ type: AnnotationType) {
        currentTool = type
        selectedElementID = nil
    }
    
    func setColor(_ color: NSColor) {
        currentColor = color
    }
    
    func setLineWidth(_ width: CGFloat) {
        currentLineWidth = width
    }
    
    func setFontSize(_ size: CGFloat) {
        currentFontSize = size
    }
    
    // MARK: - Drawing
    
    func mouseDown(at point: CGPoint, with event: NSEvent) {
        saveState()
        
        switch currentTool {
        case .freehand:
            isDrawing = true
            freehandPoints = [point]
            
        case .text:
            showTextInput(at: point)
            
        case .sequenceNumber:
            sequenceCounter += 1
            let element = AnnotationElement(
                type: .sequenceNumber,
                startPoint: point,
                endPoint: point,
                color: currentColor,
                lineWidth: currentLineWidth,
                fontSize: currentFontSize,
                text: "\(sequenceCounter)",
                sequenceNumber: sequenceCounter
            )
            elements.append(element)
            view?.needsDisplay = true
            
        default:
            isDrawing = true
            currentElement = AnnotationElement(
                type: currentTool,
                startPoint: point,
                endPoint: point,
                color: currentColor,
                lineWidth: currentLineWidth,
                fontSize: currentFontSize
            )
        }
    }
    
    func mouseDragged(at point: CGPoint, with event: NSEvent) {
        guard isDrawing else { return }
        
        switch currentTool {
        case .freehand:
            freehandPoints.append(point)
            
        default:
            currentElement?.endPoint = point
        }
    }
    
    func mouseUp(at point: CGPoint, with event: NSEvent) {
        guard isDrawing else { return }
        isDrawing = false
        
        switch currentTool {
        case .freehand:
            guard freehandPoints.count > 1 else { return }
            let element = AnnotationElement(
                type: .freehand,
                startPoint: freehandPoints.first!,
                endPoint: freehandPoints.last!,
                color: currentColor,
                lineWidth: currentLineWidth
            )
            // Store points in a custom way - use startPoint as reference
            elements.append(element)
            freehandPoints = []
            
        default:
            if let element = currentElement {
                elements.append(element)
                currentElement = nil
            }
        }
        
        view?.needsDisplay = true
    }
    
    func mouseMoved(at point: CGPoint) {
        // Update cursor based on hover
    }
    
    func handleKeyEvent(_ event: NSEvent) {
        // Handle keyboard shortcuts for annotation
        switch event.keyCode {
        case 15: // R - Rectangle
            selectTool(.rectangle)
        case 31: // O - Circle
            selectTool(.circle)
        case 37: // L - Line
            selectTool(.line)
        case 0: // A - Arrow
            selectTool(.arrow)
        case 17: // T - Text
            selectTool(.text)
        case 46: // M - Mosaic
            selectTool(.mosaic)
        case 3: // F - Freehand
            selectTool(.freehand)
        case 45: // N - Number
            selectTool(.sequenceNumber)
        default:
            break
        }
    }
    
    // MARK: - Text Input
    
    private func showTextInput(at point: CGPoint) {
        guard let view = view else { return }
        
        let textField = NSTextField(frame: NSRect(x: point.x, y: point.y - 20, width: 200, height: 24))
        textField.font = NSFont.systemFont(ofSize: currentFontSize)
        textField.textColor = currentColor
        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.stringValue = ""
        textField.delegate = self
        textField.tag = 999
        
        view.addSubview(textField)
        view.window?.makeFirstResponder(textField)
        
        // Store reference for when editing ends
        currentElement = AnnotationElement(
            type: .text,
            startPoint: point,
            endPoint: NSPoint(x: point.x + 200, y: point.y + 30),
            color: currentColor,
            fontSize: currentFontSize
        )
    }
    
    // MARK: - Delete
    
    func deleteSelected() {
        if let id = selectedElementID {
            saveState()
            elements.removeAll { $0.id == id }
            selectedElementID = nil
        } else if let last = elements.last {
            saveState()
            elements.removeLast()
        }
    }
    
    // MARK: - Undo/Redo
    
    private func saveState() {
        undoStack.append(elements)
        redoStack.removeAll()
    }
    
    func undo() {
        guard !undoStack.isEmpty else { return }
        redoStack.append(elements)
        elements = undoStack.removeLast()
    }
    
    func redo() {
        guard !redoStack.isEmpty else { return }
        undoStack.append(elements)
        elements = redoStack.removeLast()
    }
    
    // MARK: - Save/Load State
    
    func saveAnnotationState() {
        Self.savedElements = elements
        Self.savedSequenceCounter = sequenceCounter
    }
    
    // MARK: - Rendering
    
    func drawAnnotations(in context: CGContext, viewBounds: NSRect) {
        for element in elements {
            drawElement(element, in: context)
        }
        
        // Draw current element being created
        if let current = currentElement, isDrawing {
            drawElement(current, in: context)
        }
        
        // Draw freehand in progress
        if isDrawing && currentTool == .freehand && freehandPoints.count > 1 {
            drawFreehand(points: freehandPoints, color: currentColor, lineWidth: currentLineWidth, in: context)
        }
    }
    
    private func drawElement(_ element: AnnotationElement, in context: CGContext) {
        context.saveGState()
        
        let color = element.color
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.withAlphaComponent(0.2).cgColor)
        context.setLineWidth(element.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        
        switch element.type {
        case .rectangle:
            context.stroke(element.rect)
            
        case .circle:
            context.strokeEllipse(in: element.rect)
            
        case .line:
            context.move(to: element.startPoint)
            context.addLine(to: element.endPoint)
            context.strokePath()
            
        case .arrow:
            drawArrow(from: element.startPoint, to: element.endPoint, color: color, lineWidth: element.lineWidth, in: context)
            
        case .freehand:
            // For stored freehand, draw a line between start and end
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(element.lineWidth)
            context.move(to: element.startPoint)
            context.addLine(to: element.endPoint)
            context.strokePath()
            
        case .text:
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: element.fontSize),
                .foregroundColor: color,
            ]
            let text = element.text.isEmpty ? "文字" : element.text
            (text as NSString).draw(
                at: NSPoint(x: element.startPoint.x, y: element.startPoint.y - element.fontSize),
                withAttributes: attrs
            )
            
        case .highlight:
            context.setFillColor(color.withAlphaComponent(0.3).cgColor)
            context.fill(element.rect)
            
        case .mosaic:
            drawMosaic(in: element.rect, in: context)
            
        case .sequenceNumber:
            // Draw circle background
            let circleRect = NSRect(
                x: element.startPoint.x - element.fontSize / 2,
                y: element.startPoint.y - element.fontSize / 2,
                width: element.fontSize,
                height: element.fontSize
            )
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: circleRect)
            
            // Draw number
            let numAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: element.fontSize * 0.6),
                .foregroundColor: NSColor.white,
            ]
            let numStr = "\(element.sequenceNumber)"
            let numSize = (numStr as NSString).size(withAttributes: numAttrs)
            (numStr as NSString).draw(
                at: NSPoint(
                    x: element.startPoint.x - numSize.width / 2,
                    y: element.startPoint.y - numSize.height / 2
                ),
                withAttributes: numAttrs
            )
        }
        
        context.restoreGState()
    }
    
    private func drawArrow(
        from start: CGPoint,
        to end: CGPoint,
        color: NSColor,
        lineWidth: CGFloat,
        in context: CGContext
    ) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(lineWidth)
        
        // Main line
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
        
        // Arrowhead
        let arrowLength: CGFloat = max(lineWidth * 4, 12)
        let arrowAngle: CGFloat = .pi / 6
        
        let dx = end.x - start.x
        let dy = end.y - start.y
        let angle = atan2(dy, dx)
        
        let p1 = CGPoint(
            x: end.x - arrowLength * cos(angle - arrowAngle),
            y: end.y - arrowLength * sin(angle - arrowAngle)
        )
        let p2 = CGPoint(
            x: end.x - arrowLength * cos(angle + arrowAngle),
            y: end.y - arrowLength * sin(angle + arrowAngle)
        )
        
        context.move(to: end)
        context.addLine(to: p1)
        context.move(to: end)
        context.addLine(to: p2)
        context.strokePath()
    }
    
    private func drawFreehand(
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat,
        in context: CGContext
    ) {
        guard points.count > 1 else { return }
        
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        
        context.move(to: points[0])
        for i in 1..<points.count {
            context.addLine(to: points[i])
        }
        context.strokePath()
    }
    
    private func drawMosaic(in rect: NSRect, in context: CGContext) {
        let mosaicSize: CGFloat = 8
        let cols = Int(rect.width / mosaicSize)
        let rows = Int(rect.height / mosaicSize)
        
        for row in 0..<rows {
            for col in 0..<cols {
                let x = rect.minX + CGFloat(col) * mosaicSize
                let y = rect.minY + CGFloat(row) * mosaicSize
                let cellRect = CGRect(x: x, y: y, width: mosaicSize, height: mosaicSize)
                
                // Random gray shade
                let gray = CGFloat.random(in: 0.3...0.7)
                context.setFillColor(CGColor(gray: gray, alpha: 1))
                context.fill(cellRect)
            }
        }
    }
}

// MARK: - NSTextFieldDelegate

extension AnnotationEngine: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let textField = obj.object as? NSTextField,
              textField.tag == 999 else { return }
        
        let text = textField.stringValue
        textField.removeFromSuperview()
        
        if !text.isEmpty, var element = currentElement {
            element.text = text
            saveState()
            elements.append(element)
            currentElement = nil
            view?.needsDisplay = true
        }
    }
}
