//
//  SettingsView.swift
//  litepaste
//

import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @StateObject private var settings = AppSettings.shared
    
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem {
                    Label("通用", systemImage: "gear")
                }
            
            HotkeySettingsTab()
                .tabItem {
                    Label("快捷键", systemImage: "command")
                }
            
            ClipboardSettingsTab()
                .tabItem {
                    Label("剪贴板", systemImage: "doc.on.clipboard")
                }
        }
        .frame(width: 500, height: 360)
    }
}

// MARK: - General Tab

struct GeneralSettingsTab: View {
    @StateObject private var settings = AppSettings.shared
    
    var body: some View {
        Form {
            Section {
                Toggle("开机自启", isOn: $settings.launchAtLogin)
                    .onChange(of: settings.launchAtLogin) { newValue in
                        toggleLaunchAtLogin(enabled: newValue)
                    }
            } header: {
                Text("启动")
            }
            
            Section {
                HStack {
                    Text("标注颜色")
                    Spacer()
                    Picker("", selection: $settings.annotationColor) {
                        ForEach(AppSettings.annotationColors, id: \.0) { item in
                            HStack {
                                Circle()
                                    .fill(item.1)
                                    .frame(width: 12, height: 12)
                                Text(item.0)
                            }
                            .tag(item.0)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 100)
                }
                
                HStack {
                    Text("线条粗细")
                    Spacer()
                    Slider(value: $settings.lineWidth, in: 1...10, step: 1)
                        .frame(width: 120)
                    Text("\(Int(settings.lineWidth))px")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 30)
                }
                
                HStack {
                    Text("字体大小")
                    Spacer()
                    Slider(value: $settings.fontSize, in: 12...48, step: 1)
                        .frame(width: 120)
                    Text("\(Int(settings.fontSize))pt")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 30)
                }
            } header: {
                Text("标注默认样式")
            }
            
            Section {
                Toggle("导出圆角", isOn: $settings.enableShadow)
                HStack {
                    Text("圆角半径")
                    Spacer()
                    Slider(value: $settings.cornerRadius, in: 0...30, step: 1)
                        .frame(width: 120)
                    Text("\(Int(settings.cornerRadius))px")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 30)
                }
            } header: {
                Text("导出")
            }
        }
        .formStyle(.grouped)
    }
    
    private func toggleLaunchAtLogin(enabled: Bool) {
        // Launch at login via Service Management or Login Items
        // For sandboxed apps, use SMAppService
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                print("Launch at login error: \(error)")
            }
        }
    }
}

// MARK: - Hotkey Tab

struct HotkeySettingsTab: View {
    @StateObject private var settings = AppSettings.shared
    @State private var isRecordingScreenshot = false
    @State private var isRecordingClipboard = false
    
    var body: some View {
        Form {
            Section {
                HStack {
                    Text("截图快捷键")
                    Spacer()
                    HotkeyRecorderView(
                        keyCode: $settings.screenshotKeyCode,
                        modifiers: $settings.screenshotModifiers,
                        isRecording: $isRecordingScreenshot,
                        label: hotkeyDisplayString(
                            keyCode: settings.screenshotKeyCode,
                            modifiers: settings.screenshotModifiers
                        )
                    )
                }
                
                HStack {
                    Text("剪贴板历史")
                    Spacer()
                    HotkeyRecorderView(
                        keyCode: $settings.clipboardKeyCode,
                        modifiers: $settings.clipboardModifiers,
                        isRecording: $isRecordingClipboard,
                        label: hotkeyDisplayString(
                            keyCode: settings.clipboardKeyCode,
                            modifiers: settings.clipboardModifiers
                        )
                    )
                }
            } header: {
                Text("全局快捷键")
            } footer: {
                Text("点击按钮后按下新的快捷键组合进行录制")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.screenshotKeyCode) { _ in reregister() }
        .onChange(of: settings.screenshotModifiers) { _ in reregister() }
        .onChange(of: settings.clipboardKeyCode) { _ in reregister() }
        .onChange(of: settings.clipboardModifiers) { _ in reregister() }
    }
    
    private func reregister() {
        HotkeyManager.shared.reregisterAll()
    }
    
    private func hotkeyDisplayString(keyCode: Int, modifiers: Int) -> String {
        var parts: [String] = []
        let mod = NSEvent.ModifierFlags(rawValue: UInt(modifiers))
        
        if mod.contains(.command) { parts.append("⌘") }
        if mod.contains(.shift) { parts.append("⇧") }
        if mod.contains(.option) { parts.append("⌥") }
        if mod.contains(.control) { parts.append("⌃") }
        
        // Map common key codes to characters
        let keyMap: [Int: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
            8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
            16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P",
            36: "Return", 49: "Space", 53: "Esc", 123: "←", 124: "→",
            125: "↓", 126: "↑",
        ]
        
        if let key = keyMap[keyCode] {
            parts.append(key)
        } else {
            parts.append("key\(keyCode)")
        }
        
        return parts.isEmpty ? "未设置" : parts.joined()
    }
}

// MARK: - Hotkey Recorder

struct HotkeyRecorderView: View {
    @Binding var keyCode: Int
    @Binding var modifiers: Int
    @Binding var isRecording: Bool
    let label: String
    
    var body: some View {
        Button(action: {
            isRecording.toggle()
            if isRecording {
                beginRecording()
            }
        }) {
            Text(isRecording ? "按下快捷键..." : label)
                .frame(width: 130)
        }
        .buttonStyle(.bordered)
        .tint(isRecording ? .red : .accentColor)
    }
    
    private func beginRecording() {
        // Set up a local event monitor
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [self] event in
            guard isRecording else { return event }
            
            // Ignore Escape to cancel
            if event.keyCode == 53 {
                isRecording = false
                return nil
            }
            
            keyCode = Int(event.keyCode)
            modifiers = Int(event.modifierFlags.intersection([.command, .shift, .option, .control]).rawValue)
            isRecording = false
            
            return nil
        }
    }
}

// MARK: - Clipboard Tab

struct ClipboardSettingsTab: View {
    @StateObject private var settings = AppSettings.shared
    
    var body: some View {
        Form {
            Section {
                HStack {
                    Text("最大保存条数")
                    Spacer()
                    TextField("", value: $settings.maxHistoryCount, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("存储限制")
            } footer: {
                Text("超过上限后，最旧的记录将被自动删除")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Section {
                Button("清空所有历史") {
                    ClipboardStore.shared.clearAll()
                }
                .foregroundColor(.red)
            } header: {
                Text("数据管理")
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    SettingsView()
}
