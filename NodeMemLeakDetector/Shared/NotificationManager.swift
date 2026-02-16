// NotificationManager.swift
// macOS UserNotification management for leak alerts

import Foundation
import UserNotifications
import AppKit

enum TestNotificationResult {
    case sent
    case permissionDenied
    case failed
}

enum AppToastStyle: String {
    case info
    case success
    case warning
    case error
}

class NotificationManager {
    static let shared = NotificationManager()
    
    private let center = UNUserNotificationCenter.current()
    private var isConfigured = false

    init() {
        configureIfNeeded()
    }

    func configureIfNeeded() {
        guard !isConfigured else { return }
        center.delegate = NotificationDelegate.shared
        setupNotificationCategories()
        isConfigured = true
    }
    
    // MARK: - Permission
    
    /// Request notification permission
    @discardableResult
    func requestPermission() async -> Bool {
        configureIfNeeded()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if granted {
                print("NotificationManager: Permission granted")
                publishToast(title: "Notifications Enabled", message: "Permission granted", style: .success)
                return true
            } else {
                print("NotificationManager: Permission denied")
                publishToast(title: "Notifications Disabled", message: "Enable notifications in System Settings", style: .warning)
                return false
            }
        } catch {
            print("NotificationManager: Error requesting permission: \(error)")
            publishToast(title: "Notification Error", message: "Could not request permission", style: .error)
            return false
        }
    }
    
    /// Check if notifications are authorized
    func isAuthorized() async -> Bool {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus
    }

    @discardableResult
    func openSystemNotificationSettings() -> Bool {
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.notifications",
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        ]

        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return true
            }
        }

        return NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
    
    // MARK: - Send Notifications
    
    /// Send a leak notification for a process
    func sendLeakNotification(for process: NodeProcess, details: LeakDetails?) async {
        configureIfNeeded()

        guard await isAuthorized() else {
            print("NotificationManager: Notification not sent (permission not granted)")
            publishToast(title: "Notification Blocked", message: "Permission not granted", style: .warning)
            return
        }

        // Check quiet hours
        if isQuietHours() {
            print("NotificationManager: Skipping notification during quiet hours")
            publishToast(title: "Quiet Hours", message: "Notification suppressed by quiet hours", style: .info)
            return
        }
        
        // Build notification content
        let content = UNMutableNotificationContent()
        content.title = "Possible Node memory leak"
        
        let growthMB = Int(details?.netGrowthMB ?? 0)
        let windowHours = details?.windowHours ?? 0
        
        content.body = "\(process.label) (PID \(process.pid)) +\(growthMB)MB over \(String(format: "%.1f", windowHours))h, now \(process.formattedRSS)"
        
        // Add severity indicator to subtitle
        if let severity = process.leakSeverity {
            content.subtitle = severity == .critical ? "Critical: Immediate attention needed" : "Warning: Monitor closely"
        }
        
        content.sound = .default
        content.categoryIdentifier = "LEAK_ALERT"
        
        // Add userInfo for potential action handling
        content.userInfo = [
            "pid": process.pid,
            "label": process.label,
            "rssMB": process.rssMB,
            "severity": process.leakSeverity?.rawValue ?? ""
        ]
        
        // Create request with unique identifier
        let identifier = "leak-\(process.pid)-\(Date().timeIntervalSince1970)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        
        do {
            try await center.add(request)
            print("NotificationManager: Sent notification for PID \(process.pid)")
            let badgeText = process.leakSeverity?.rawValue ?? "LEAK"
            publishToast(title: "\(badgeText) Notification Sent", message: "\(process.label) (PID \(process.pid))", style: process.leakSeverity == .critical ? .error : .warning)
        } catch {
            print("NotificationManager: Failed to send notification: \(error)")
            publishToast(title: "Notification Error", message: "Failed to send leak notification", style: .error)
        }
    }

    func sendTestNotification() async -> TestNotificationResult {
        configureIfNeeded()

        guard await isAuthorized() else {
            publishToast(title: "Notifications Disabled", message: "Enable notifications in System Settings", style: .warning)
            return .permissionDenied
        }

        let content = UNMutableNotificationContent()
        content.title = "Node Memory Monitor"
        content.body = "Test notification sent successfully."
        content.subtitle = "Notifications are configured"
        content.sound = .default
        content.categoryIdentifier = "LEAK_ALERT"

        let request = UNNotificationRequest(
            identifier: "test-\(Date().timeIntervalSince1970)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )

        do {
            try await center.add(request)
            publishToast(title: "Test Notification Sent", message: "You should see a banner shortly", style: .success)
            return .sent
        } catch {
            print("NotificationManager: Failed to send test notification: \(error)")
            publishToast(title: "Test Notification Failed", message: "Could not schedule the test notification", style: .error)
            return .failed
        }
    }
    
    /// Send a summary notification for multiple leaks
    func sendSummaryNotification(processes: [NodeProcess]) async {
        configureIfNeeded()

        guard !processes.isEmpty else { return }

        guard await isAuthorized() else {
            print("NotificationManager: Summary not sent (permission not granted)")
            return
        }
        
        if isQuietHours() { return }
        
        let content = UNMutableNotificationContent()
        content.title = "Multiple Node memory leaks detected"
        
        let labels = processes.prefix(3).map { $0.label }
        let labelsText = labels.joined(separator: ", ")
        let totalGrowth = processes.compactMap { $0.leakDetails?.netGrowthMB }.reduce(0, +)
        
        content.body = "\(processes.count) processes: \(labelsText)\(processes.count > 3 ? "..." : "") (+\(Int(totalGrowth))MB total)"
        content.sound = .default
        
        let identifier = "leak-summary-\(Date().timeIntervalSince1970)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        
        do {
            try await center.add(request)
        } catch {
            print("NotificationManager: Failed to send summary notification: \(error)")
        }
    }
    
    // MARK: - Quiet Hours
    
    private func isQuietHours() -> Bool {
        guard Settings.shared.quietHoursEnabled else { return false }
        
        let now = Calendar.current.component(.hour, from: Date())
        let start = Settings.shared.quietHoursStart
        let end = Settings.shared.quietHoursEnd
        
        if start <= end {
            // Simple range (e.g., 9-17)
            return now >= start && now < end
        } else {
            // Wraps midnight (e.g., 22-7)
            return now >= start || now < end
        }
    }
    
    // MARK: - Notification Actions
    
    /// Set up notification categories and actions
    func setupNotificationCategories() {
        let viewAction = UNNotificationAction(
            identifier: "VIEW_PROCESS",
            title: "View Details",
            options: [.foreground]
        )
        
        let dismissAction = UNNotificationAction(
            identifier: "DISMISS",
            title: "Dismiss",
            options: []
        )
        
        let snoozeAction = UNNotificationAction(
            identifier: "SNOOZE",
            title: "Snooze 1 hour",
            options: []
        )
        
        let category = UNNotificationCategory(
            identifier: "LEAK_ALERT",
            actions: [viewAction, snoozeAction, dismissAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        
        center.setNotificationCategories([category])
    }
    
    // MARK: - Clear Notifications
    
    /// Clear all delivered notifications
    func clearAllNotifications() {
        center.removeAllDeliveredNotifications()
    }
    
    /// Clear notifications for a specific PID
    func clearNotifications(for pid: Int32) {
        center.getDeliveredNotifications { notifications in
            let identifiersToRemove = notifications
                .filter { $0.request.content.userInfo["pid"] as? Int32 == pid }
                .map { $0.request.identifier }
            
            self.center.removeDeliveredNotifications(withIdentifiers: identifiersToRemove)
        }
    }
}

private extension NotificationManager {
    func publishToast(title: String, message: String, style: AppToastStyle) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .appToast,
                object: nil,
                userInfo: [
                    "title": title,
                    "message": message,
                    "style": style.rawValue
                ]
            )
        }
    }
}

// MARK: - Notification Delegate

class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    
    static let shared = NotificationDelegate()
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Show notification even when app is in foreground
        return [.banner, .sound, .badge]
    }
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        
        switch response.actionIdentifier {
        case "VIEW_PROCESS":
            // Post notification to open process details
            if let pid = userInfo["pid"] as? Int32 {
                NotificationCenter.default.post(
                    name: .showProcessDetails,
                    object: nil,
                    userInfo: ["pid": pid]
                )
            }
            
        case "SNOOZE":
            // Implement snooze - could update throttle time
            if let pid = userInfo["pid"] as? Int32 {
                // Add 1 hour to throttle
                print("Snoozed notifications for PID \(pid)")
            }
            
        case "DISMISS", UNNotificationDefaultActionIdentifier, UNNotificationDismissActionIdentifier:
            // Default handling
            break
            
        default:
            break
        }
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let showProcessDetails = Notification.Name("showProcessDetails")
    static let appToast = Notification.Name("appToast")
}
