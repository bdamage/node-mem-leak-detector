// Models.swift
// Shared data models for Node Memory Leak Detector

import Foundation
import ServiceManagement

enum SharedContainerConfig {
    static let appGroupIdentifier = "group.com.nodemem.leakdetector"

    static var useAppGroup: Bool {
        #if DEBUG
            return ProcessInfo.processInfo.environment["NODE_MEM_USE_APP_GROUP"] == "1"
        #else
            return true
        #endif
    }
}

// MARK: - Process Models

struct NodeProcess: Codable, Identifiable, Equatable, Hashable {
    var id: Int32 { pid }
    let pid: Int32
    var label: String
    var rssMB: Double
    var listeningPorts: [UInt16]?
    var leakSeverity: LeakSeverity?
    var leakDetails: LeakDetails?

    func hash(into hasher: inout Hasher) {
        hasher.combine(pid)
    }

    var formattedPorts: String? {
        guard let ports = listeningPorts, !ports.isEmpty else { return nil }
        return ports.map { String($0) }.joined(separator: ", ")
    }

    var formattedRSS: String {
        if rssMB >= 1024 {
            return String(format: "%.1f GB", rssMB / 1024)
        } else {
            return String(format: "%.0f MB", rssMB)
        }
    }
}

enum LeakSeverity: String, Codable {
    case warning = "LEAK?"
    case critical = "LEAK!"

    var color: String {
        switch self {
        case .warning: return "orange"
        case .critical: return "red"
        }
    }
}

struct LeakDetails: Codable, Equatable, Hashable {
    let netGrowthMB: Double
    let growthPercent: Double
    let slopeMBPerMin: Double
    let dropRatio: Double
    let windowHours: Double
    let consecutiveEvaluations: Int
}

// MARK: - History Models

struct Sample: Codable, Equatable {
    let timestamp: Date
    let rssMB: Double
}

struct PIDHistory: Codable {
    let pid: Int32
    var label: String
    var samples: [Sample]
    var lastSeen: Date?
    var consecutiveLeakEvaluations: Int = 0
}

// MARK: - Snapshot Model (stored in App Group)

struct Snapshot: Codable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var processes: [NodeProcess]
    var perPIDHistory: [Int32: PIDHistory]
    var totalRSSHistory: [Sample]
    var lastUpdated: Date
    var notificationLog: [NotificationLogEntry]?

    init(
        schemaVersion: Int = Snapshot.currentSchemaVersion,
        processes: [NodeProcess],
        perPIDHistory: [Int32: PIDHistory],
        totalRSSHistory: [Sample],
        lastUpdated: Date,
        notificationLog: [NotificationLogEntry]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.processes = processes
        self.perPIDHistory = perPIDHistory
        self.totalRSSHistory = totalRSSHistory
        self.lastUpdated = lastUpdated
        self.notificationLog = notificationLog
    }
}

struct NotificationLogEntry: Codable {
    let pid: Int32
    let severity: LeakSeverity
    let timestamp: Date
}

// MARK: - Settings

class Settings: ObservableObject {
    static let shared = Settings()
    static let supportedRefreshIntervalsSeconds: [Int] = [
        10, 20, 30, 60, 120, 300, 600, 900, 1800, 3600,
    ]

    private let defaults: UserDefaults

    @Published var samplingIntervalSeconds: Int {
        didSet {
            defaults.set(samplingIntervalSeconds, forKey: "samplingIntervalSeconds")
        }
    }

    @Published var sensitivity: Sensitivity {
        didSet {
            defaults.set(sensitivity.rawValue, forKey: "sensitivity")
        }
    }

    @Published var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: "notificationsEnabled")
        }
    }

    @Published var launchAtLoginEnabled: Bool {
        didSet {
            defaults.set(launchAtLoginEnabled, forKey: "launchAtLoginEnabled")
        }
    }

    @Published var quietHoursStart: Int {
        didSet {
            defaults.set(quietHoursStart, forKey: "quietHoursStart")
        }
    }

    @Published var quietHoursEnd: Int {
        didSet {
            defaults.set(quietHoursEnd, forKey: "quietHoursEnd")
        }
    }

    @Published var quietHoursEnabled: Bool {
        didSet {
            defaults.set(quietHoursEnabled, forKey: "quietHoursEnabled")
        }
    }

    init() {
        if SharedContainerConfig.useAppGroup,
            let groupDefaults = UserDefaults(suiteName: SharedContainerConfig.appGroupIdentifier)
        {
            self.defaults = groupDefaults
        } else {
            self.defaults = .standard
        }

        let savedIntervalSeconds: Int
        if let seconds = defaults.object(forKey: "samplingIntervalSeconds") as? Int {
            savedIntervalSeconds = seconds
        } else if let legacyMinutes = defaults.object(forKey: "samplingIntervalMinutes") as? Int {
            savedIntervalSeconds = legacyMinutes * 60
        } else {
            savedIntervalSeconds = 300
        }

        self.samplingIntervalSeconds =
            Settings.supportedRefreshIntervalsSeconds.contains(savedIntervalSeconds)
            ? savedIntervalSeconds : 300
        self.sensitivity =
            Sensitivity(rawValue: defaults.string(forKey: "sensitivity") ?? "medium") ?? .medium
        self.notificationsEnabled = defaults.object(forKey: "notificationsEnabled") as? Bool ?? true
        self.launchAtLoginEnabled =
            defaults.object(forKey: "launchAtLoginEnabled") as? Bool ?? false
        self.quietHoursStart = defaults.object(forKey: "quietHoursStart") as? Int ?? 22
        self.quietHoursEnd = defaults.object(forKey: "quietHoursEnd") as? Int ?? 7
        self.quietHoursEnabled = defaults.object(forKey: "quietHoursEnabled") as? Bool ?? false
    }

    func refreshIntervalLabel(for seconds: Int) -> String {
        if seconds < 60 {
            return "\(seconds) seconds"
        }

        let minutes = seconds / 60
        if minutes >= 60 {
            let hours = minutes / 60
            return hours == 1 ? "1 hour" : "\(hours) hours"
        }

        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }

    enum Sensitivity: String, CaseIterable {
        case low, medium, high

        var thresholds: LeakThresholds {
            switch self {
            case .low:
                return LeakThresholds(
                    netGrowthMB: 300,
                    growthPercent: 0.50,
                    slopeMBPerMin: 2.5,
                    dropRatio: 0.15,
                    criticalNetGrowthMB: 700,
                    criticalSlopeMBPerMin: 5.0,
                    consecutiveRequired: 4
                )
            case .medium:
                return LeakThresholds(
                    netGrowthMB: 200,
                    growthPercent: 0.30,
                    slopeMBPerMin: 1.5,
                    dropRatio: 0.20,
                    criticalNetGrowthMB: 500,
                    criticalSlopeMBPerMin: 3.0,
                    consecutiveRequired: 3
                )
            case .high:
                return LeakThresholds(
                    netGrowthMB: 100,
                    growthPercent: 0.20,
                    slopeMBPerMin: 1.0,
                    dropRatio: 0.25,
                    criticalNetGrowthMB: 300,
                    criticalSlopeMBPerMin: 2.0,
                    consecutiveRequired: 2
                )
            }
        }
    }
}

struct LeakThresholds {
    let netGrowthMB: Double
    let growthPercent: Double
    let slopeMBPerMin: Double
    let dropRatio: Double
    let criticalNetGrowthMB: Double
    let criticalSlopeMBPerMin: Double
    let consecutiveRequired: Int
}

enum LaunchAtLoginResult {
    case success
    case failed
}

final class LoginItemManager {
    static let shared = LoginItemManager()

    private init() {}

    var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> LaunchAtLoginResult {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                return .success
            } catch {
                print("LoginItemManager: Failed to update launch at login state: \(error)")
                return .failed
            }
        }

        print("LoginItemManager: Launch at login requires macOS 13+")
        return .failed
    }
}
