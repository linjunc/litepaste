//
//  AnnotationEngine.swift
//  litepaste
//

import AppKit
import Foundation

// MARK: - Annotation Types

enum AnnotationTool: String, CaseIterable {
    case rectangle    = "矩形"
    case circle       = "圆形"
    case line         = "直线"
    case arrow        = "箭头"
    case highlight    = "高亮"
    case pencil       = "画笔"
    case text         = "文字"
    case number       = "序号"
    case mosaic       = "马赛克"
    
    var icon: String {
        switch self {
        case .rectangle: return "square"
        case .circle: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .highlight: return "highlighter"
        case .pencil: return "pencil"
        case .text: return "textformat"
        case .number: return "number.circle"
        case .mosaic: return "checkerboard.rectangle"
        }
    }
}

// MARK: - Annotation Element

struct AnnotationElement: Identifiable {
    let id: UUID
    var tool: AnnotationTool
    var rect: CGRect          // bounding box
    var points: [CGPoint]     // for pencil/line
    var color: CodableColor
    var lineWidth: CGFloat
    var text: String          // for text annotation
    var fontSize: CGFloat     // for text
    var number: Int           // for number annotation
    var filled: Bool          // for highlight
    
    init(
        id: UUID = UUID(),
        tool: AnnotationTool,
        rect: CGRect = .zero,
        points: [CGPoint] = [],
        color: CodableColor = CodableColor(color: .systemRed),
        lineWidth: CGFloat = 3,
        text: String = "",
        fontSize: CGFloat = 20,
        number: Int = 0,
        filled: Bool = false
    ) {
        self.id = id
        self.tool = tool
        self.rect = rect
        self.points = points
        self.color = color
        self.lineWidth = lineWidth
        self.text = text
        self.fontSize = fontSize
        self.number = number
        self.filled = filled
    }
}

// MARK: - Codable Color Wrapper

struct CodableColor: Codable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double
    
    init(color: NSColor) {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        self.red = Double(rgb.redComponent)
        self.green = Double(rgb.greenComponent)
        self.blue = Double(rgb.blueComponent)
        self.alpha = Double(rgb.alphaComponent)
    }
    
    init(red: Double, green: Double, blue: Double, alpha: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
    
    var nsColor: NSColor {
        NSColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
}

// MARK: - Annotation Engine

@MainActor
final class AnnotationEngine: ObservableObject {
    
    @Published var elements: [AnnotationElement] = []
    @Published var currentTool: AnnotationTool = .rectangle
    @Published var currentColor: NSColor = .systemRed
    @Published var currentLineWidth: CGFloat = 3
    @Published var currentFontSize: CGFloat = 20
    @Published var numberCounter: Int = 1
    
    // Undo/Redo stacks
    private var undoStack: [[AnnotationElement]] = []
    private var redoStack: [[AnnotationElement]] = []
    
    // Drawing state
    var isDrawing: Bool = false
    var drawingElement: AnnotationElement?
    private var pencilPoints: [CGPoint] = []
    
    // MARK: - Element Management
    
    func beginDrawing(at point: CGPoint) {
        isDrawing = true
        
        switch currentTool {
        case .pencil:
            pencilPoints = [point]
            drawingElement = AnnotationElement(
                tool: .pencil,
                points: pencilPoints,
                color: CodableColor(color: currentColor),
                lineWidth: currentLineWidth
            )
        case .text:
            // Text tool: create element immediately and prompt for input
            let element = AnnotationElement(
                tool: .text,
                rect: CGRect(origin: point, size: CGSize(width: 200, height: 30)),
                color: CodableColor(color: currentColor),
                fontSize: currentFontSize
            )
            pushUndo()
            elements.append(element)
            isDrawing = false
        case .number:
            let element = AnnotationElement(
                tool: .number,
                rect: CGRect(origin: point, size: CGSize(width: 30, height: 30)),
                color: CodableColor(color: currentColor),
                lineWidth: currentLineWidth,
                number: numberCounter
            )
            pushUndo()
            elements.append(element)
            numberCounter += 1
            isDrawing = false
        default:
            drawingElement = AnnotationElement(
                tool: currentTool,
                rect: CGRect(origin: point, size: .zero),
                color: CodableColor(color: currentColor),
                lineWidth: currentLineWidth,
                filled: currentTool == .highlight
            )
        }
    }
    
    func continueDrawing(to point: CGPoint) {
        guard isDrawing else { return }
        
        switch currentTool {
        case .pencil:
            pencilPoints.append(point)
            drawingElement?.points = pencilPoints
        default:
            if var element = drawingElement {
                let origin = element.rect.origin
                element.rect = CGRect(
                    x: min(origin.x, point.x),
                    y: min(origin.y, point.y),
                    width: abs(point.x - origin.x),
                    height: abs(point.y - origin.y)
                )
                drawingElement = element
            }
        }
    }
    
    func endDrawing() {
        guard isDrawing else { return }
        isDrawing = false
        
        if let element = drawingElement {
            // Only add if the element has meaningful size
            let minSize: CGFloat = 3
            if element.rect.width >= minSize || element.rect.height >= minSize || element.tool == .pencil {
                pushUndo()
                elements.append(element)
            }
        }
        
        drawingElement = nil
        pencilPoints = []
    }
    
    func deleteElement(_ id: UUID) {
        pushUndo()
        elements.removeAll { $0.id == id }
    }
    
    func clearAll() {
        pushUndo()
        elements.removeAll()
        numberCounter = 1
    }
    
    // MARK: - Undo / Redo
    
    private func pushUndo() {
        undoStack.append(elements)
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
    }
    
    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(elements)
        elements = prev
    }
    
    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(elements)
        elements = next
    }
    
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    
    // MARK: - Rendering
    
    func renderAnnotations(on image: NSImage) -> NSImage {
        let size = image.size
        let result = NSImage(size: size)
        
        result.lockFocus()
        
        guard let ctx = NSGraphicsContext.current?.cgContext else {
            result.unlockFocus()
            return image
        }
        
        // Draw original image
        image.draw(in: NSRect(origin: .zero, size: size))
        
        // Draw all elements
        for element in elements {
            drawElement(element, in: ctx, scale: 1.0)
        }
        
        // Draw current drawing element
        if let drawing = drawingElement {
            drawElement(drawing, in: ctx, scale: 1.0)
        }
        
        result.unlockFocus()
        return result
    }
    
    func drawElement(_ element: AnnotationElement, in ctx: CGContext, scale: CGFloat = 1.0) {
        let rect = element.rect
        let color = element.color.nsColor
        
        ctx.saveGState()
        
        switch element.tool {
        case .rectangle:
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(element.lineWidth * scale)
            ctx.stroke(rect)
            
        case .circle:
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(element.lineWidth * scale)
            ctx.strokeEllipse(in: rect)
            
        case .line:
            if element.points.count >= 2 {
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(element.lineWidth * scale)
                ctx.move(to: element.points[0])
                ctx.addLine(to: element.points[1])
                ctx.strokePath()
            } else {
                // Draw from rect corners
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(element.lineWidth * scale)
                ctx.move(to: CGPoint(x: rect.minX, y: rect.minY))
                ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                ctx.strokePath()
            }
            
        case .arrow:
            drawArrow(from: CGPoint(x: rect.minX, y: rect.maxY),
                      to: CGPoint(x: rect.maxX, y: rect.minY),
                      color: color,
                      lineWidth: element.lineWidth * scale,
                      in: ctx)
            
        case .highlight:
            ctx.setFillColor(color.withAlphaComponent(0.35).cgColor)
            ctx.fill(rect)
            
        case .pencil:
            guard element.points.count > 1 else { break }
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(element.lineWidth * scale)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.move(to: element.points[0])
            for i in 1..<element.points.count {
                ctx.addLine(to: element.points[i])
            }
            ctx.strokePath()
            
        case .text:
            let font = NSFont.systemFont(ofSize: element.fontSize * scale, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .strokeColor: NSColor.black,
                .strokeWidth: -2,
            ]
            let str = NSAttributedString(string: element.text.isEmpty ? "文字" : element.text, attributes: attrs)
            str.draw(at: rect.origin)
            
        case .number:
            let circleRadius: CGFloat = 14 * scale
            let center = CGPoint(x: rect.midX, y: rect.midY)
            
            // Filled circle
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(
                x: center.x - circleRadius,
                y: center.y - circleRadius,
                width: circleRadius * 2,
                height: circleRadius * 2
            ))
            
            // Number text
            let font = NSFont.systemFont(ofSize: 16 * scale, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.white,
            ]
            let str = NSAttributedString(string: "\(element.number)", attributes: attrs)
            let strSize = str.size()
            let textOrigin = CGPoint(
                x: center.x - strSize.width / 2,
                y: center.y - strSize.height / 2
            )
            str.draw(at: textOrigin)
            
        case .mosaic:
            // Mosaic/pixelation effect
            applyMosaic(in: rect, in: ctx)
        }
        
        ctx.restoreGState()
    }
    
    // MARK: - Arrow Drawing
    
    private func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, lineWidth: CGFloat, in ctx: CGContext) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        
        // Shaft
        ctx.move(to: start)
        ctx.addLine(to: end)
        ctx.strokePath()
        
        // Arrowhead
        let headLength: CGFloat = max(lineWidth * 4, 12)
        let angle = atan2(end.y - start.y, end.x - start.x)
        
        let p1 = CGPoint(
            x: end.x - headLength * cos(angle - .pi / 6),
            y: end.y - headLength * sin(angle - .pi / 6)
        )
        let p2 = CGPoint(
            x: end.x - headLength * cos(angle + .pi / 6),
            y: end.y - headLength * sin(angle + .pi / 6)
        )
        
        ctx.move(to: end)
        ctx.addLine(to: p1)
        ctx.move(to: end)
        ctx.addLine(to: p2)
        ctx.strokePath()
    }
    
    // MARK: - Mosaic Effect
    
    private func applyMosaic(in rect: CGRect, in ctx: CGContext) {
        let blockSize: CGFloat = 10
        let cols = Int(ceil(rect.width / blockSize))
        let rows = Int(ceil(rect.height / blockSize))
        
        for row in 0..<rows {
            for col in 0..<cols {
                let blockRect = CGRect(
                    x: rect.origin.x + CGFloat(col) * blockSize,
                    y: rect.origin.y + CGFloat(row) * blockSize,
                    width: min(blockSize, rect.maxX - (rect.origin.x + CGFloat(col) * blockSize)),
                    height: min(blockSize, rect.maxY - (rect.origin.y + CGFloat(row) * blockSize))
                )
                
                // Sample center pixel color from the context
                if let pixelColor = samplePixel(at: CGPoint(x: blockRect.midX, y: blockRect.midY), in: ctx) {
                    ctx.setFillColor(pixelColor.cgColor)
                    ctx.fill(blockRect)
                } else {
                    // Fallback: gray mosaic
                    let gray = CGFloat.random(in: 0.3...0.7)
                    ctx.setFillColor(NSColor(white: gray, alpha: 1).cgColor)
                    ctx.fill(blockRect)
                }
            }
        }
    }
    
    private func samplePixel(at point: CGPoint, in ctx: CGContext) -> NSColor? {
        guard let cgImage = ctx.makeImage() else { return nil }
        
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixel: [UInt8] = [0, 0, 0, 0]
        
        guard let bitmapCtx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        
        bitmapCtx.draw(cgImage, in: CGRect(x: -point.x, y: -point.y, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
        
        return NSColor(red: CGFloat(pixel[0]) / 255,
                       green: CGFloat(pixel[1]) / 255,
                       blue: CGFloat(pixel[2]) / 255,
                       alpha: CGFloat(pixel[3]) / 255)
    }
    
    // MARK: - Serialization
    
    func serialize() -> Data? {
        // Simple JSON encoding of element data
        let dict = elements.map { el -> [String: Any] in
            return [
                "id": el.id.uuidString,
                "tool": el.tool.rawValue,
                "rect": ["x": el.rect.origin.x, "y": el.rect.origin.y, "w": el.rect.width, "h": el.rect.height],
                "points": el.points.map { ["x": $0.x, "y": $0.y] },
                "color": ["r": el.color.red, "g": el.color.green, "b": el.color.blue, "a": el.color.alpha],
                "lineWidth": el.lineWidth,
                "text": el.text,
                "fontSize": el.fontSize,
                "number": el.number,
                "filled": el.filled,
            ]
        }
        return try? JSONSerialization.data(withJSONObject: dict)
    }
    
    func deserialize(from data: Data) {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        elements = dict.compactMap { d -> AnnotationElement? in
            guard let toolRaw = d["tool"] as? String,
                  let tool = AnnotationTool(rawValue: toolRaw),
                  let idStr = d["id"] as? String,
                  let id = UUID(uuidString: idStr),
                  let rectDict = d["rect"] as? [String: CGFloat],
                  let colorDict = d["color"] as? [String: Double] else { return nil }
            
            let rect = CGRect(
                x: rectDict["x"] ?? 0, y: rectDict["y"] ?? 0,
                width: rectDict["w"] ?? 0, height: rectDict["h"] ?? 0
            )
            
            let points = (d["points"] as? [[String: CGFloat]])?.map { CGPoint(x: $0["x"] ?? 0, y: $0["y"] ?? 0) } ?? []
            
            let color = CodableColor(
                red: colorDict["r"] ?? 1,
                green: colorDict["g"] ?? 0,
                blue: colorDict["b"] ?? 0,
                alpha: colorDict["a"] ?? 1
            )
            
            return AnnotationElement(
                id: id,
                tool: tool,
                rect: rect,
                points: points,
                color: color,
                lineWidth: d["lineWidth"] as? CGFloat ?? 3,
                text: d["text"] as? String ?? "",
                fontSize: d["fontSize"] as? CGFloat ?? 20,
                number: d["number"] as? Int ?? 0,
                filled: d["filled"] as? Bool ?? false
            )
        }
    }
}
