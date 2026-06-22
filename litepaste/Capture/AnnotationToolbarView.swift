//
//  AnnotationToolbarView.swift
//  litepaste
//

import SwiftUI

struct AnnotationToolbarView: View {
    @ObservedObject var engine: AnnotationEngine
    @State private var hoveredTool: AnnotationTool?
    
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onConfirm: () -> Void
    let onCancel: () -> Void
    
    var body: some View {
        HStack(spacing: 2) {
            // Tool buttons
            ForEach(AnnotationTool.allCases, id: \.self) { tool in
                toolButton(tool)
            }
            
            Divider()
                .frame(height: 20)
                .padding(.horizontal, 4)
            
            // Color picker
            colorPicker
            
            // Line width
            lineWidthControl
            
            Divider()
                .frame(height: 20)
                .padding(.horizontal, 4)
            
            // Undo / Redo
            actionButton(icon: "arrow.uturn.backward", enabled: engine.canUndo) { onUndo() }
            actionButton(icon: "arrow.uturn.forward", enabled: engine.canRedo) { onRedo() }
            
            Divider()
                .frame(height: 20)
                .padding(.horizontal, 4)
            
            // Confirm / Cancel
            actionButton(icon: "xmark", color: .red) { onCancel() }
            actionButton(icon: "checkmark", color: .green) { onConfirm() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
    }
    
    // MARK: - Tool Button
    
    @ViewBuilder
    private func toolButton(_ tool: AnnotationTool) -> some View {
        let isSelected = engine.currentTool == tool
        
        Button(action: {
            engine.currentTool = tool
        }) {
            VStack(spacing: 2) {
                Image(systemName: tool.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 22)
            }
            .background(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(tool.rawValue)
    }
    
    // MARK: - Color Picker
    
    private var colorPicker: some View {
        Menu {
            ForEach(presetColors, id: \.self) { color in
                Button(action: { engine.currentColor = color }) {
                    HStack {
                        Circle()
                            .fill(Color(color))
                            .frame(width: 12, height: 12)
                        Text(colorName(color))
                    }
                }
            }
        } label: {
            Circle()
                .fill(Color(engine.currentColor))
                .frame(width: 18, height: 18)
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                )
        }
        .menuStyle(.borderlessButton)
        .frame(width: 28, height: 28)
    }
    
    // MARK: - Line Width
    
    private var lineWidthControl: some View {
        Menu {
            ForEach([1, 2, 3, 5, 8], id: \.self) { width in
                Button("\(width)px") {
                    engine.currentLineWidth = CGFloat(width)
                }
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "lineweight")
                    .font(.system(size: 10))
                Text("\(Int(engine.currentLineWidth))")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
            }
            .frame(width: 36, height: 22)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .menuStyle(.borderlessButton)
    }
    
    // MARK: - Action Button
    
    @ViewBuilder
    private func actionButton(icon: String, enabled: Bool = true, color: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(enabled ? color : .secondary.opacity(0.4))
                .frame(width: 28, height: 22)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
    
    // MARK: - Preset Colors
    
    private var presetColors: [NSColor] {
        [.systemRed, .systemOrange, .systemYellow, .systemGreen,
         .systemBlue, .systemPurple, .systemPink, .white, .black]
    }
    
    private func colorName(_ color: NSColor) -> String {
        if color == .systemRed { return "红色" }
        if color == .systemOrange { return "橙色" }
        if color == .systemYellow { return "黄色" }
        if color == .systemGreen { return "绿色" }
        if color == .systemBlue { return "蓝色" }
        if color == .systemPurple { return "紫色" }
        if color == .systemPink { return "粉色" }
        if color == .white { return "白色" }
        if color == .black { return "黑色" }
        return "自定义"
    }
}
