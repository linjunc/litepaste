//
//  SettingsView.swift
//  litepaste
//

import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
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
        }
        .frame(width: 440, height: 300)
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
                Toggle("点击后自动粘贴", isOn: $settings.pasteDirectly)
                
                Toggle("显示图片预览", isOn: $settings.showImagePreview)
                
                Toggle("截图自动添加圆角阴影", isOn: $settings.addRoundedCorners)
                
                HStack {
                    Text("最大保存条数")
                    Spacer()
                    TextField("", value: $settings.maxHistoryCount, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("剪贴板")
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
            }
        }
        .formStyle(.grouped)
    }
    
    private func toggleLaunchAtLogin(enabled: Bool) {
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
    @State private var isRecording = false
    @State private var recordingTarget: String? = nil
    
    var body: some View {
        Form {
            Section {
                HStack {
                    Text("打开剪贴板")
                    Spacer()
                    HotkeyRecorderView(
                        keyCode: $settings.clipboardKeyCode,
                        modifiers: $settings.clipboardModifiers,
                        isRecording: Binding(
                            get: { recordingTarget == "clipboard" },
                            set: { if $0 { recordingTarget = "clipboard"; isRecording = true } else { recordingTarget = nil; isRecording = false } }
                        ),
                        label: hotkeyDisplayString(
                            keyCode: settings.clipboardKeyCode,
                            modifiers: settings.clipboardModifiers
                        )
                    )
                }
                
                HStack {
                    Text("截图标注")
                    Spacer()
                    HotkeyRecorderView(
                        keyCode: $settings.screenshotKeyCode,
                        modifiers: $settings.screenshotModifiers,
                        isRecording: Binding(
                            get: { recordingTarget == "screenshot" },
                            set: { if $0 { recordingTarget = "screenshot"; isRecording = true } else { recordingTarget = nil; isRecording = false } }
                        ),
                        label: hotkeyDisplayString(
                            keyCode: settings.screenshotKeyCode,
                            modifiers: settings.screenshotModifiers
                        )
                    )
                }
            } header: {
                Text("全局快捷键")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("点击按钮后按下新的快捷键组合进行录制")
                    Text("按下 Esc 取消录制")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.clipboardKeyCode) { _ in reregister() }
        .onChange(of: settings.clipboardModifiers) { _ in reregister() }
        .onChange(of: settings.screenshotKeyCode) { _ in reregister() }
        .onChange(of: settings.screenshotModifiers) { _ in reregister() }
    }
    
    private func reregister() {
        HotkeyManager.shared.reregisterAll()
    }
    
    private func hotkeyDisplayString(keyCode: Int, modifiers: Int) -> String {
        var parts: [String] = []
        let mod = NSEvent.ModifierFlags(rawValue: UInt(modifiers))
        
        if mod.contains(.control) { parts.append("⌃") }
        if mod.contains(.option) { parts.append("⌥") }
        if mod.contains(.shift) { parts.append("⇧") }
        if mod.contains(.command) { parts.append("⌘") }
        
        let keyMap: [Int: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
            8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
            16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P",
            36: "↩", 49: "Space", 53: "Esc", 123: "←", 124: "→",
            125: "↓", 126: "↑",
        ]
        
        if let key = keyMap[keyCode] {
            parts.append(key)
        } else if keyCode != 0 {
            parts.append("key\(keyCode)")
        }
        
        return parts.isEmpty ? "点击设置" : parts.joined()
    }
}

// MARK: - Hotkey Recorder

struct HotkeyRecorderView: NSViewRepresentable {
    @Binding var keyCode: Int
    @Binding var modifiers: Int
    @Binding var isRecording: Bool
    let label: String
    
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: label, target: context.coordinator, action: #selector(Coordinator.toggleRecording))
        button.bezelStyle = .rounded
        button.setButtonType(.momentaryPushIn)
        return button
    }
    
    func updateNSView(_ nsView: NSButton, context: Context) {
        nsView.title = isRecording ? "按下快捷键…" : label
        nsView.contentTintColor = isRecording ? .systemRed : nil
        context.coordinator.isRecording = isRecording
        context.coordinator.keyCode = $keyCode
        context.coordinator.modifiers = $modifiers
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject {
        var parent: HotkeyRecorderView
        var isRecording = false
        var keyCode: Binding<Int>
        var modifiers: Binding<Int>
        private var monitor: Any?
        
        init(_ parent: HotkeyRecorderView) {
            self.parent = parent
            self.keyCode = parent.$keyCode
            self.modifiers = parent.$modifiers
            super.init()
        }
        
        @objc func toggleRecording() {
            isRecording.toggle()
            parent.isRecording = isRecording
            
            if isRecording {
                startRecording()
            } else {
                stopRecording()
            }
        }
        
        private func startRecording() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                guard let self = self, self.isRecording else { return event }
                
                if event.keyCode == 53 {
                    self.stopRecording()
                    self.parent.isRecording = false
                    return nil
                }
                
                self.keyCode.wrappedValue = Int(event.keyCode)
                self.modifiers.wrappedValue = Int(event.modifierFlags.intersection([.command, .shift, .option, .control]).rawValue)
                self.stopRecording()
                self.parent.isRecording = false
                return nil
            }
        }
        
        private func stopRecording() {
            if let monitor = monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            isRecording = false
        }
        
        deinit {
            stopRecording()
        }
    }
}

#Preview {
    SettingsView()
}
