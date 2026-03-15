// SettingsView.swift
// Settings view for Node Memory Leak Detector

import SwiftUI
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var settings = Settings.shared
    @State private var notificationStatusMessage: String?
    @State private var notificationAuthorizationStatus: UNAuthorizationStatus = .notDetermined
    @State private var launchAtLoginStatusMessage: String?
    @State private var showNotificationAlert = false
    @State private var notificationAlertTitle = ""
    @State private var notificationAlertMessage = ""
    @State private var shouldOfferOpenSettings = false
    private let notificationManager = NotificationManager.shared
    
    var body: some View {
        TabView {
            generalSettings
                .tabItem {
                    Label("General", systemImage: "gear")
                }
            
            notificationSettings
                .tabItem {
                    Label("Notifications", systemImage: "bell")
                }
            
            advancedSettings
                .tabItem {
                    Label("Advanced", systemImage: "slider.horizontal.3")
                }
        }
        .frame(width: 450, height: 350)
        .task {
            notificationAuthorizationStatus = await notificationManager.authorizationStatus()
            settings.launchAtLoginEnabled = LoginItemManager.shared.isEnabled
        }
        .alert(notificationAlertTitle, isPresented: $showNotificationAlert) {
            if shouldOfferOpenSettings {
                Button("Open Settings") {
                    _ = notificationManager.openSystemNotificationSettings()
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(notificationAlertMessage)
        }
    }
    
    // MARK: - General Settings
    
    private var generalSettings: some View {
        Form {
            Section {
                Picker("Auto Refresh Interval", selection: $settings.samplingIntervalSeconds) {
                    ForEach(Settings.supportedRefreshIntervalsSeconds, id: \.self) { interval in
                        Text(settings.refreshIntervalLabel(for: interval)).tag(interval)
                    }
                }
                .pickerStyle(.menu)
                .help("How often the app refreshes process memory usage")
                .onChange(of: settings.samplingIntervalSeconds) { _, _ in
                    appState.setupTimer()
                }
                
                Picker("Leak Detection Sensitivity", selection: $settings.sensitivity) {
                    ForEach(Settings.Sensitivity.allCases, id: \.self) { sensitivity in
                        Text(sensitivity.rawValue.capitalized).tag(sensitivity)
                    }
                }
                .pickerStyle(.segmented)
                .help("How aggressively to detect memory leaks")

                Toggle("Launch at Login", isOn: $settings.launchAtLoginEnabled)
                    .help("Automatically start the app when you sign in")
                    .onChange(of: settings.launchAtLoginEnabled) { _, isEnabled in
                        let result = LoginItemManager.shared.setEnabled(isEnabled)
                        switch result {
                        case .success:
                            launchAtLoginStatusMessage = isEnabled
                                ? "Launch at login enabled"
                                : "Launch at login disabled"
                        case .failed:
                            launchAtLoginStatusMessage = "Could not update launch at login. Check signing and permissions."
                            settings.launchAtLoginEnabled = LoginItemManager.shared.isEnabled
                        }
                    }

                if let launchAtLoginStatusMessage {
                    Text(launchAtLoginStatusMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                sensitivityDescription
            } header: {
                Text("Monitoring")
            }
            
            Section {
                HStack {
                    Text("Storage Used")
                    Spacer()
                    Text(storageUsed)
                        .foregroundColor(.secondary)
                }
                
                Button("Clear History Data") {
                    AppGroupSnapshotStore().clear()
                }
                .foregroundColor(.red)
            } header: {
                Text("Data")
            }
        }
        .formStyle(.grouped)
        .padding()
    }
    
    @ViewBuilder
    private var sensitivityDescription: some View {
        let thresholds = settings.sensitivity.thresholds
        VStack(alignment: .leading, spacing: 4) {
            Text("Current thresholds:")
                .font(.caption)
                .foregroundColor(.secondary)
            Text("• Growth: ≥\(Int(thresholds.netGrowthMB))MB or ≥\(Int(thresholds.growthPercent * 100))%")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text("• Slope: ≥\(String(format: "%.1f", thresholds.slopeMBPerMin)) MB/min")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text("• Max drops: ≤\(Int(thresholds.dropRatio * 100))% of intervals")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.top, 4)
    }
    
    private var storageUsed: String {
        let bytes = AppGroupSnapshotStore().storageSize()
        if bytes >= 1024 * 1024 {
            return String(format: "%.1f MB", Double(bytes) / 1024 / 1024)
        } else if bytes >= 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024)
        } else {
            return "\(bytes) bytes"
        }
    }
    
    // MARK: - Notification Settings
    
    private var notificationSettings: some View {
        Form {
            Section {
                Toggle("Enable Notifications", isOn: $settings.notificationsEnabled)
                    .help("Send notifications when memory leaks are detected")
                
                if settings.notificationsEnabled {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("You'll receive notifications when:")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        HStack(spacing: 16) {
                            Label("Warning detected", systemImage: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Label("Critical leak", systemImage: "exclamationmark.octagon.fill")
                                .foregroundColor(.red)
                        }
                        .font(.caption)
                    }
                    .padding(.top, 4)
                }
            } header: {
                Text("Alerts")
            }
            
            Section {
                Toggle("Enable Quiet Hours", isOn: $settings.quietHoursEnabled)
                
                if settings.quietHoursEnabled {
                    HStack {
                        Picker("From", selection: $settings.quietHoursStart) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(formatHour(hour)).tag(hour)
                            }
                        }
                        .frame(width: 120)
                        
                        Text("to")
                        
                        Picker("To", selection: $settings.quietHoursEnd) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(formatHour(hour)).tag(hour)
                            }
                        }
                        .frame(width: 120)
                    }
                    
                    Text("No notifications will be sent during quiet hours")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("Quiet Hours")
            }
            
            Section {
                Button("Request Permission") {
                    Task {
                        let granted = await notificationManager.requestPermission()
                        let currentStatus = await notificationManager.authorizationStatus()
                        await MainActor.run {
                            notificationAuthorizationStatus = currentStatus
                            notificationStatusMessage = granted
                                ? "Notification permission granted"
                                : "Notification permission denied"
                        }
                    }
                }
                
                Button("Test Notification") {
                    sendTestNotification()
                }

                if let notificationStatusMessage {
                    Text(notificationStatusMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if notificationAuthorizationStatus == .denied {
                    Button("Open System Notification Settings") {
                        _ = notificationManager.openSystemNotificationSettings()
                    }

                    Text("Permission was denied. Enable notifications for this app in System Settings.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("System")
            }
        }
        .formStyle(.grouped)
        .padding()
    }
    
    private func formatHour(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h a"
        let date = Calendar.current.date(from: DateComponents(hour: hour)) ?? Date()
        return formatter.string(from: date)
    }
    
    private func sendTestNotification() {
        Task {
            let currentStatus = await notificationManager.authorizationStatus()
            await MainActor.run {
                notificationAuthorizationStatus = currentStatus
            }

            guard currentStatus == .authorized else {
                await MainActor.run {
                    notificationStatusMessage = "Click Request Permission first, then test notification"
                    notificationAlertTitle = "Permission Required"
                    notificationAlertMessage = "Notifications are not enabled for this app. Use Request Permission in Settings."
                    shouldOfferOpenSettings = currentStatus == .denied
                    showNotificationAlert = true
                }
                return
            }

            let sent = await notificationManager.sendTestNotification()
            await MainActor.run {
                switch sent {
                case .sent:
                    notificationStatusMessage = "Test notification scheduled"
                    notificationAlertTitle = "Test Sent"
                    notificationAlertMessage = "A test notification was scheduled successfully."
                    shouldOfferOpenSettings = false
                case .permissionDenied:
                    notificationStatusMessage = "Enable notifications in System Settings to send test alerts"
                    notificationAlertTitle = "Notifications Disabled"
                    notificationAlertMessage = "macOS is currently blocking notifications for this app. Enable them in System Settings."
                    shouldOfferOpenSettings = true
                case .failed:
                    notificationStatusMessage = "Failed to send test notification"
                    notificationAlertTitle = "Test Failed"
                    notificationAlertMessage = "The app could not schedule a test notification."
                    shouldOfferOpenSettings = false
                }
                showNotificationAlert = true
            }
        }
    }
    
    // MARK: - Advanced Settings
    
    private var advancedSettings: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("How Leak Detection Works")
                        .font(.headline)
                    
                    Text("""
                    The detector monitors each Node.js process's RSS (Resident Set Size) memory over time. A memory leak is suspected when:
                    
                    1. **Net Growth**: Memory has grown significantly (≥200MB or ≥30%)
                    2. **Slope**: The growth rate is sustained (≥1.5 MB/min)
                    3. **Drop Ratio**: Memory rarely decreases (≤20% of intervals)
                    
                    All conditions must be met. A "Critical" warning requires higher thresholds sustained over multiple evaluation cycles.
                    """)
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            } header: {
                Text("About Detection")
            }
            
            Section {
                HStack {
                    Text("History Window")
                    Spacer()
                    Text("24 hours")
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("Max Data Points")
                    Spacer()
                    Text("288 per process")
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("Stale Data Grace Period")
                    Spacer()
                    Text("2 hours")
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("Notification Throttle")
                    Spacer()
                    Text("2 hours per PID")
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("System Limits")
            }
            
            Section {
                Link("View on GitHub", destination: URL(string: "https://github.com")!)
                Link("Report an Issue", destination: URL(string: "https://github.com")!)
            } header: {
                Text("Help")
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

// MARK: - Preview

#if DEBUG
struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .environmentObject(AppState())
    }
}
#endif
