// AppState.swift
// Central app state management

import Combine
import SwiftUI

@MainActor
class AppState: ObservableObject {
    @Published var processes: [NodeProcess] = []
    @Published var lastRefresh: Date?
    @Published var isRefreshing = false

    private let scanner = ProcessScanner()
    private let store = AppGroupSnapshotStore()
    private let leakDetector = LeakDetector()
    private let notificationManager = NotificationManager.shared

    private var refreshTimer: Timer?
    private var nodeChangeWatcher: Timer?
    private var lastKnownNodePIDs: Set<Int32> = []
    private var lastNodeChangeRefreshAt: Date = .distantPast

    init() {
        loadSettings()
        setupTimer()
        setupNodeChangeWatcher()
        Task {
            await refresh()
            lastKnownNodePIDs = Set(scanner.scanNodePIDs())
        }
    }

    deinit {
        refreshTimer?.invalidate()
        nodeChangeWatcher?.invalidate()
    }

    func loadSettings() {
        // Settings are loaded from UserDefaults (shared via App Group)
    }

    func setupTimer() {
        let interval = TimeInterval(Settings.shared.samplingIntervalSeconds)
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) {
            [weak self] _ in
            Task { @MainActor in
                await self?.refresh()
            }
        }
    }

    private func setupNodeChangeWatcher() {
        nodeChangeWatcher?.invalidate()
        nodeChangeWatcher = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) {
            [weak self] _ in
            Task { @MainActor in
                await self?.refreshIfNodeProcessSetChanged()
            }
        }
    }

    private func refreshIfNodeProcessSetChanged() async {
        let currentPIDs = Set(scanner.scanNodePIDs())

        if lastKnownNodePIDs.isEmpty {
            lastKnownNodePIDs = currentPIDs
            return
        }

        guard currentPIDs != lastKnownNodePIDs else { return }

        let minAutoRefreshGap: TimeInterval = 5
        let now = Date()
        guard now.timeIntervalSince(lastNodeChangeRefreshAt) >= minAutoRefreshGap else {
            lastKnownNodePIDs = currentPIDs
            return
        }

        lastKnownNodePIDs = currentPIDs
        lastNodeChangeRefreshAt = now
        await refresh()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        // Scan processes
        let scannedProcesses = scanner.scanNodeProcesses()

        // Get current snapshot from store
        let snapshot =
            store.load()
            ?? Snapshot(processes: [], perPIDHistory: [:], totalRSSHistory: [], lastUpdated: Date())

        // Update histories
        let now = Date()
        var newPerPIDHistory = snapshot.perPIDHistory

        // Calculate total RSS
        let totalRSS = scannedProcesses.reduce(0) { $0 + $1.rssMB }

        // Update per-PID histories
        for process in scannedProcesses {
            var history =
                newPerPIDHistory[process.pid]
                ?? PIDHistory(pid: process.pid, label: process.label, samples: [])
            history.label = process.label
            history.samples.append(Sample(timestamp: now, rssMB: process.rssMB))
            history.samples = RingBuffer.downsample(
                history.samples, maxPoints: 288, windowHours: 24)
            newPerPIDHistory[process.pid] = history
        }

        // Update total RSS history
        var totalHistory = snapshot.totalRSSHistory
        totalHistory.append(Sample(timestamp: now, rssMB: totalRSS))
        totalHistory = RingBuffer.downsample(totalHistory, maxPoints: 288, windowHours: 24)

        // Cleanup stale PIDs
        newPerPIDHistory = RingBuffer.cleanupStalePIDs(
            newPerPIDHistory, activePIDs: Set(scannedProcesses.map { $0.pid }), graceHours: 2)

        // Detect leaks and handle notifications
        var processesWithLeakStatus: [NodeProcess] = []
        for var process in scannedProcesses {
            if let history = newPerPIDHistory[process.pid] {
                let (severity, details) = leakDetector.evaluate(history: history)
                let previousSeverity = snapshot.processes.first { $0.pid == process.pid }?
                    .leakSeverity
                process.leakSeverity = severity
                process.leakDetails = details

                // Check for notification
                if Settings.shared.notificationsEnabled {
                    if shouldNotify(
                        pid: process.pid, newSeverity: severity, previousSeverity: previousSeverity),
                        let actualSeverity = severity
                    {
                        await notificationManager.sendLeakNotification(
                            for: process, details: details)
                        store.recordNotification(pid: process.pid, severity: actualSeverity)
                    }
                }
            }
            processesWithLeakStatus.append(process)
        }

        // Save updated snapshot
        let newSnapshot = Snapshot(
            processes: processesWithLeakStatus,
            perPIDHistory: newPerPIDHistory,
            totalRSSHistory: totalHistory,
            lastUpdated: now
        )
        store.save(newSnapshot)

        // Update UI state
        self.processes = processesWithLeakStatus.sorted { $0.rssMB > $1.rssMB }
        self.lastRefresh = now
    }

    private func shouldNotify(
        pid: Int32, newSeverity: LeakSeverity?, previousSeverity: LeakSeverity?
    ) -> Bool {
        guard let severity = newSeverity else { return false }

        // Check throttle
        if let lastNotified = store.lastNotificationTime(for: pid, severity: severity) {
            let throttleHours: TimeInterval = 2 * 60 * 60
            if Date().timeIntervalSince(lastNotified) < throttleHours {
                return false
            }
        }

        // Notify on transition to warning/critical or escalation
        switch (previousSeverity, severity) {
        case (nil, .warning), (nil, .critical):
            return true
        case (.warning, .critical):
            return true
        default:
            return false
        }
    }
}
