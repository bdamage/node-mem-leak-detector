// AppGroupSnapshotStore.swift
// Shared storage using App Group container for JSON snapshots

import Foundation

class AppGroupSnapshotStore {
    
    private let snapshotFileName = "snapshot.json"
    
    private var containerURL: URL? {
        if SharedContainerConfig.useAppGroup {
            return FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: SharedContainerConfig.appGroupIdentifier
            )
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return appSupport?.appendingPathComponent("NodeMemLeakDetector", isDirectory: true)
    }
    
    private var snapshotURL: URL? {
        containerURL?.appendingPathComponent(snapshotFileName)
    }
    
    // MARK: - Snapshot Operations
    
    /// Load the current snapshot from App Group storage
    func load() -> Snapshot? {
        guard let url = snapshotURL else {
            print("AppGroupSnapshotStore: Could not resolve storage URL")
            return nil
        }
        
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            if let snapshot = try? decoder.decode(Snapshot.self, from: data) {
                return snapshot
            }

            if let legacy = try? decoder.decode(LegacySnapshot.self, from: data) {
                let migrated = Snapshot(
                    schemaVersion: Snapshot.currentSchemaVersion,
                    processes: legacy.processes,
                    perPIDHistory: legacy.perPIDHistory,
                    totalRSSHistory: legacy.totalRSSHistory,
                    lastUpdated: legacy.lastUpdated,
                    notificationLog: legacy.notificationLog
                )
                save(migrated)
                print("AppGroupSnapshotStore: Migrated legacy snapshot to schema v\(Snapshot.currentSchemaVersion)")
                return migrated
            }

            throw NSError(domain: "AppGroupSnapshotStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unsupported snapshot schema"])
        } catch {
            print("AppGroupSnapshotStore: Failed to load snapshot: \(error)")
            return nil
        }
    }
    
    /// Save a snapshot to App Group storage
    func save(_ snapshot: Snapshot) {
        guard let url = snapshotURL else {
            print("AppGroupSnapshotStore: Could not resolve storage URL")
            return
        }
        
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(snapshot)
            
            if let parentDirectory = url.deletingLastPathComponent() as URL? {
                try FileManager.default.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
            }
            
            try data.write(to: url, options: .atomic)
        } catch {
            print("AppGroupSnapshotStore: Failed to save snapshot: \(error)")
        }
    }
    
    // MARK: - Notification Log Operations
    
    /// Record that a notification was sent for a PID
    func recordNotification(pid: Int32, severity: LeakSeverity) {
        guard var snapshot = load() else { return }
        
        var log = snapshot.notificationLog ?? []
        log.append(NotificationLogEntry(pid: pid, severity: severity, timestamp: Date()))
        
        // Keep only last 100 entries to bound storage
        if log.count > 100 {
            log = Array(log.suffix(100))
        }
        
        snapshot.notificationLog = log
        save(snapshot)
    }
    
    /// Get the last notification time for a PID and severity
    func lastNotificationTime(for pid: Int32, severity: LeakSeverity) -> Date? {
        guard let snapshot = load(),
              let log = snapshot.notificationLog else { return nil }
        
        return log
            .filter { $0.pid == pid && $0.severity == severity }
            .map { $0.timestamp }
            .max()
    }
    
    // MARK: - Cleanup
    
    /// Clear all stored data
    func clear() {
        guard let url = snapshotURL else { return }
        
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            print("AppGroupSnapshotStore: Failed to clear snapshot: \(error)")
        }
    }
    
    /// Get storage size in bytes
    func storageSize() -> Int64 {
        guard let url = snapshotURL else { return 0 }
        
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            return attributes[.size] as? Int64 ?? 0
        } catch {
            return 0
        }
    }
}

private struct LegacySnapshot: Codable {
    var processes: [NodeProcess]
    var perPIDHistory: [Int32: PIDHistory]
    var totalRSSHistory: [Sample]
    var lastUpdated: Date
    var notificationLog: [NotificationLogEntry]?
}

// MARK: - Widget-specific accessor

extension AppGroupSnapshotStore {
    
    /// Get a lightweight snapshot for widget display
    func loadForWidget() -> WidgetSnapshot? {
        guard let snapshot = load() else { return nil }
        
        let totalRSS = snapshot.processes.reduce(0) { $0 + $1.rssMB }
        let processCount = snapshot.processes.count
        
        // Get top processes by RSS (limit varies by widget size, max 5)
        let topProcesses = Array(snapshot.processes.sorted { $0.rssMB > $1.rssMB }.prefix(5))
        
        // Get recent total RSS history for sparkline (last 24 points)
        let recentHistory = Array(snapshot.totalRSSHistory.suffix(24))
        
        return WidgetSnapshot(
            processCount: processCount,
            totalRSSMB: totalRSS,
            topProcesses: topProcesses,
            rssHistory: recentHistory,
            lastUpdated: snapshot.lastUpdated
        )
    }
}

/// Lightweight snapshot for widget display
struct WidgetSnapshot {
    let processCount: Int
    let totalRSSMB: Double
    let topProcesses: [NodeProcess]
    let rssHistory: [Sample]
    let lastUpdated: Date
    
    var formattedTotalRSS: String {
        if totalRSSMB >= 1024 {
            return String(format: "%.1f GB", totalRSSMB / 1024)
        } else {
            return String(format: "%.0f MB", totalRSSMB)
        }
    }
    
    var formattedLastUpdated: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: lastUpdated, relativeTo: Date())
    }
}
