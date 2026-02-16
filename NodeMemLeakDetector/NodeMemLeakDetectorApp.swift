// NodeMemLeakDetectorApp.swift
// Main app entry point for Node Memory Leak Detector
// macOS 14+

import SwiftUI

@main
struct NodeMemLeakDetectorApp: App {
    @StateObject private var appState = AppState()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
        }
        .windowResizability(.contentSize)
        
        #if os(macOS)
        SwiftUI.Settings {
            SettingsView()
                .environmentObject(appState)
        }
        #endif
    }
}
