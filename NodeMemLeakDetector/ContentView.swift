// ContentView.swift
// Main host app view for Node Memory Leak Detector

import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedProcessID: Int32?
    @State private var toast: InAppToast?
    @State private var toastDismissTask: Task<Void, Never>?
    
    var body: some View {
        VStack(spacing: 0) {
            headerView
            Divider()

            if appState.processes.isEmpty {
                emptyStateView
            } else {
                compactMainView
            }
        }
        .frame(minWidth: 360, idealWidth: 460, maxWidth: 560, minHeight: 520, idealHeight: 620)
        .background(WindowAutoSizer())
        .overlay(alignment: .top) {
            if let toast {
                InAppToastView(toast: toast)
                    .padding(.top, 10)
                    .padding(.horizontal, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1000)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                toolbarButtons
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showProcessDetails)) { notification in
            if let pid = notification.userInfo?["pid"] as? Int32 {
                selectedProcessID = pid
            }
        }
        .onChange(of: appState.processes) { _, processes in
            if let selectedProcessID,
               !processes.contains(where: { $0.pid == selectedProcessID }) {
                self.selectedProcessID = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .appToast)) { notification in
            guard let title = notification.userInfo?["title"] as? String,
                  let message = notification.userInfo?["message"] as? String,
                  let styleRaw = notification.userInfo?["style"] as? String,
                  let style = AppToastStyle(rawValue: styleRaw) else {
                return
            }

            showToast(InAppToast(title: title, message: message, style: style))
        }
        .onDisappear {
            toastDismissTask?.cancel()
        }
        .animation(.easeInOut(duration: 0.2), value: toast?.id)
    }

    private func showToast(_ newToast: InAppToast) {
        toastDismissTask?.cancel()
        toast = newToast

        toastDismissTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    self.toast = nil
                }
            }
        }
    }

    private var selectedProcess: NodeProcess? {
        guard let selectedProcessID else { return nil }
        return appState.processes.first { $0.pid == selectedProcessID }
    }

    private var compactMainView: some View {
        GeometryReader { geometry in
            let listHeight = selectedProcess == nil
                ? geometry.size.height
                : max(180, geometry.size.height * 0.36)

            VStack(spacing: 0) {
                processList
                    .frame(height: listHeight)

                if let process = selectedProcess {
                    Divider()
                    ProcessDetailView(process: process)
                        .id(process.pid)
                        .frame(height: max(260, geometry.size.height - listHeight - 1))
                }
            }
        }
    }
    
    private var headerView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "memorychip")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                
                Text("Node Processes")
                    .font(.headline)
                
                Spacer()
                
                Text("\(appState.processes.count)")
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(Capsule())
            }
            
            HStack {
                Text("Total RSS:")
                    .foregroundColor(.secondary)
                Text(totalRSSFormatted)
                    .fontWeight(.medium)
                
                Spacer()
                
                if let lastRefresh = appState.lastRefresh {
                    Text("Updated \(lastRefresh, formatter: timeFormatter)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .font(.caption)
            
            // Mini sparkline for total RSS
            if let snapshot = AppGroupSnapshotStore().load(), !snapshot.totalRSSHistory.isEmpty {
                SparklineView(samples: Array(snapshot.totalRSSHistory.suffix(30)), height: 25)
                    .padding(.top, 4)
            }
        }
        .padding()
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Spacer()
            
            Image(systemName: "cpu")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            
            Text("No Node.js Processes")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text("Start a Node.js application to see it here")
                .font(.caption)
                .foregroundColor(.secondary)
            
            Button("Refresh") {
                Task {
                    await appState.refresh()
                }
            }
            .buttonStyle(.bordered)
            
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
    
    private var processList: some View {
        List(selection: $selectedProcessID) {
            ForEach(appState.processes) { process in
                ProcessRowView(process: process) { pid in
                    _ = ProcessScanner.killProcess(pid: pid)
                    Task {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        await appState.refresh()
                    }
                }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedProcessID = process.pid
                    }
                    .tag(process.pid)
            }
        }
        .listStyle(.sidebar)
    }
    
    // MARK: - Toolbar
    
    @ViewBuilder
    private var toolbarButtons: some View {
        Button {
            Task {
                await appState.refresh()
            }
        } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
        }
        .disabled(appState.isRefreshing)
        .keyboardShortcut("r", modifiers: .command)
    }
    
    // MARK: - Helpers
    
    private var totalRSSFormatted: String {
        let total = appState.processes.reduce(0) { $0 + $1.rssMB }
        if total >= 1024 {
            return String(format: "%.1f GB", total / 1024)
        } else {
            return String(format: "%.0f MB", total)
        }
    }
    
    private var timeFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter
    }
}

private struct InAppToast: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
    let style: AppToastStyle
}

private struct InAppToastView: View {
    let toast: InAppToast

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: iconName)
                .foregroundColor(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                Text(toast.message)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 3)
    }

    private var iconName: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private var backgroundColor: Color {
        switch toast.style {
        case .info: return .blue
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}

private struct WindowAutoSizer: NSViewRepresentable {
    final class Coordinator {
        var didApply = false
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        applySizeIfNeeded(from: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        applySizeIfNeeded(from: nsView, coordinator: context.coordinator)
    }

    private func applySizeIfNeeded(from view: NSView, coordinator: Coordinator) {
        guard !coordinator.didApply else { return }

        DispatchQueue.main.async {
            guard let window = view.window else { return }

            let screenWidth = window.screen?.visibleFrame.width ?? NSScreen.main?.visibleFrame.width ?? 1440
            let targetWidth = max(380, min(560, screenWidth / 3))
            let targetSize = NSSize(width: targetWidth, height: 620)

            window.setContentSize(targetSize)
            coordinator.didApply = true
        }
    }
}

// MARK: - Process Row View

struct ProcessRowView: View {
    let process: NodeProcess
    var onKill: ((Int32) -> Void)?
    @State private var showingKillConfirmation = false
    
    var body: some View {
        HStack {
            // Leak indicator
            if let severity = process.leakSeverity {
                LeakBadge(severity: severity)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(process.label)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(1)
                
                HStack(spacing: 6) {
                    Text("PID \(process.pid)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    if let ports = process.formattedPorts {
                        Text(":")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.5))
                        
                        Text(ports)
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                }
            }
            
            Spacer()
            
            Text(process.formattedRSS)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(process.leakSeverity != nil ? .orange : .primary)
            
            // Kill button
            Button {
                showingKillConfirmation = true
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary.opacity(0.6))
            }
            .buttonStyle(.plain)
            .help("Kill process")
            .confirmationDialog(
                "Kill \(process.label)?",
                isPresented: $showingKillConfirmation,
                titleVisibility: .visible
            ) {
                Button("Kill (SIGTERM)", role: .destructive) {
                    onKill?(process.pid)
                }
                Button("Force Kill (SIGKILL)", role: .destructive) {
                    _ = ProcessScanner.killProcess(pid: process.pid, force: true)
                    onKill?(process.pid)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("PID \(process.pid) will be terminated.")
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Leak Badge

struct LeakBadge: View {
    let severity: LeakSeverity
    
    var body: some View {
        Text(severity.rawValue)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(severity == .critical ? Color.red : Color.orange)
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

// MARK: - Process Detail View

struct ProcessDetailView: View {
    let process: NodeProcess
    @State private var history: PIDHistory?
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                processHeader
                
                Divider()
                
                // Memory chart
                memoryChartSection
                
                // Leak analysis (if applicable)
                if let details = process.leakDetails {
                    Divider()
                    leakAnalysisSection(details: details)
                }
            }
            .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            loadHistory()
        }
        .onChange(of: process.pid) { _, _ in
            loadHistory()
        }
    }
    
    private var processHeader: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(process.label)
                        .font(.title2)
                        .fontWeight(.semibold)
                    
                    if let severity = process.leakSeverity {
                        LeakBadge(severity: severity)
                    }
                }
                
                Text("PID: \(process.pid)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing) {
                Text(process.formattedRSS)
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundColor(process.leakSeverity != nil ? .orange : .primary)
                
                Text("Resident Memory")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
    
    private var memoryChartSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Memory History")
                .font(.headline)
            
            if let history = history, !history.samples.isEmpty {
                SparklineView(
                    samples: history.samples,
                    lineColor: process.leakSeverity == .critical ? .red : 
                              (process.leakSeverity == .warning ? .orange : .blue),
                    fillColor: process.leakSeverity == .critical ? .red.opacity(0.2) :
                              (process.leakSeverity == .warning ? .orange.opacity(0.2) : .blue.opacity(0.2)),
                    height: 120,
                    showMinMax: true
                )
                .padding()
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                
                // Stats
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    statItem(title: "Samples", value: "\(history.samples.count)")
                    statItem(title: "Window", value: formatWindow(history.samples))
                    statItem(title: "Min", value: formatMB(history.samples.map(\.rssMB).min() ?? 0))
                    statItem(title: "Max", value: formatMB(history.samples.map(\.rssMB).max() ?? 0))
                }
                .padding(.top, 8)
            } else {
                Text("No history data available")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }
    
    @ViewBuilder
    private func leakAnalysisSection(details: LeakDetails) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Why Flagged?")
                    .font(.headline)
                
                Spacer()
                
                if let severity = process.leakSeverity {
                    Text(severity == .critical ? "Critical" : "Warning")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(severity == .critical ? .red : .orange)
                }
            }
            
            VStack(spacing: 8) {
                analysisRow(
                    title: "Net Growth",
                    value: String(format: "+%.0f MB", details.netGrowthMB),
                    description: "Memory increase over window",
                    isWarning: details.netGrowthMB >= 200
                )
                
                analysisRow(
                    title: "Growth Rate",
                    value: String(format: "%.0f%%", details.growthPercent * 100),
                    description: "Percentage increase from start",
                    isWarning: details.growthPercent >= 0.30
                )
                
                analysisRow(
                    title: "Slope",
                    value: String(format: "%.2f MB/min", details.slopeMBPerMin),
                    description: "Average growth rate",
                    isWarning: details.slopeMBPerMin >= 1.5
                )
                
                analysisRow(
                    title: "Drop Ratio",
                    value: String(format: "%.0f%%", details.dropRatio * 100),
                    description: "Intervals with memory decrease",
                    isWarning: details.dropRatio <= 0.20
                )
                
                if details.consecutiveEvaluations > 0 {
                    analysisRow(
                        title: "Consecutive",
                        value: "\(details.consecutiveEvaluations)",
                        description: "Consecutive leak detections",
                        isWarning: details.consecutiveEvaluations >= 3
                    )
                }
            }
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
    
    private func analysisRow(title: String, value: String, description: String, isWarning: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.medium)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Text(value)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(isWarning ? .orange : .primary)
        }
    }
    
    private func statItem(title: String, value: String) -> some View {
        VStack(alignment: .center, spacing: 2) {
            Text(value)
                .font(.system(.body, design: .monospaced))
                .fontWeight(.medium)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
    
    private func loadHistory() {
        if let snapshot = AppGroupSnapshotStore().load() {
            history = snapshot.perPIDHistory[process.pid]
        }
    }
    
    private func formatMB(_ mb: Double) -> String {
        if mb >= 1024 {
            return String(format: "%.1f GB", mb / 1024)
        } else {
            return String(format: "%.0f MB", mb)
        }
    }
    
    private func formatWindow(_ samples: [Sample]) -> String {
        guard let first = samples.first, let last = samples.last else { return "N/A" }
        let hours = last.timestamp.timeIntervalSince(first.timestamp) / 3600
        if hours >= 24 {
            return String(format: "%.1fd", hours / 24)
        } else {
            return String(format: "%.1fh", hours)
        }
    }
}

// MARK: - Preview

#if DEBUG
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(AppState())
    }
}
#endif
