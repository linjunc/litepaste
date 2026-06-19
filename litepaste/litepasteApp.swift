//
//  litepasteApp.swift
//  litepaste
//
//  Created by 林俊丞 on 2026/6/19.
//

import SwiftUI
import AppKit

@main
struct litepasteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            SettingsView()
        }
        .windowResizability(.contentSize)
    }
}
