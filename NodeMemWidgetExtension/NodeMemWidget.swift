// NodeMemWidget.swift
// WidgetKit widget for Node Memory Leak Detector

import WidgetKit
import SwiftUI

// MARK: - Widget Entry

struct NodeMemEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    
    static var placeholder: NodeMemEntry {
        NodeMemEntry(
            date: Date(),
            snapshot: WidgetSnapshot(
                processCount: 3,
                totalRSSMB: 512,
                topProcesses: [
                    NodeProcess(pid: 1234, label: "next dev", rssMB: 256, leakSeverity: nil, leakDetails: nil),
                    NodeProcess(pid: 5678, label: "api-server.js", rssMB: 180, leakSeverity: .warning, leakDetails: nil),
                    NodeProcess(pid: 9012, label: "worker.js", rssMB: 76, leakSeverity: nil, leakDetails: nil)
                ],
                rssHistory: (0..<20).map { i in
                    Sample(timestamp: Date().addingTimeInterval(Double(-i) * 300), rssMB: Double(400 + i * 5))
                }.reversed(),
                lastUpdated: Date()
            )
        )
    }
    
    static var empty: NodeMemEntry {
        NodeMemEntry(date: Date(), snapshot: nil)
    }
}

// MARK: - Timeline Provider

struct NodeMemProvider: TimelineProvider {
    private let store = AppGroupSnapshotStore()
    
    func placeholder(in context: Context) -> NodeMemEntry {
        .placeholder
    }
    
    func getSnapshot(in context: Context, completion: @escaping (NodeMemEntry) -> Void) {
        if context.isPreview {
            completion(.placeholder)
        } else {
            let snapshot = store.loadForWidget()
            completion(NodeMemEntry(date: Date(), snapshot: snapshot))
        }
    }
    
    func getTimeline(in context: Context, completion: @escaping (Timeline<NodeMemEntry>) -> Void) {
        let snapshot = store.loadForWidget()
        let entry = NodeMemEntry(date: Date(), snapshot: snapshot)
        
        // Refresh every 5 minutes
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 5, to: Date()) ?? Date()
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        
        completion(timeline)
    }
}

// MARK: - Widget Views

struct NodeMemWidgetEntryView: View {
    var entry: NodeMemEntry
    @Environment(\.widgetFamily) var family
    
    var body: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry)
        }
    }
}

// MARK: - Small Widget

struct SmallWidgetView: View {
    let entry: NodeMemEntry
    
    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 6) {
                // Header
                HStack {
                    Image(systemName: "memorychip")
                        .font(.caption)
                    Text("Node")
                        .font(.caption)
                        .fontWeight(.semibold)
                    Spacer()
                    Text("\(snapshot.processCount)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                // Total RSS
                Text(snapshot.formattedTotalRSS)
                    .font(.title)
                    .fontWeight(.bold)
                
                // Sparkline
                if !snapshot.rssHistory.isEmpty {
                    MiniSparklineView(samples: Array(snapshot.rssHistory), color: .blue)
                        .frame(height: 20)
                }
                
                Spacer()
                
                // Last updated
                Text(snapshot.formattedLastUpdated)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding()
        } else {
            emptyView
        }
    }
    
    private var emptyView: some View {
        VStack {
            Image(systemName: "cpu")
                .font(.title)
                .foregroundColor(.secondary)
            Text("No Node processes")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
    }
}

// MARK: - Medium Widget

struct MediumWidgetView: View {
    let entry: NodeMemEntry
    
    var body: some View {
        if let snapshot = entry.snapshot {
            HStack(spacing: 16) {
                // Left side: summary
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "memorychip")
                            .font(.caption)
                        Text("Node • \(snapshot.processCount)")
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    
                    Text(snapshot.formattedTotalRSS)
                        .font(.title)
                        .fontWeight(.bold)
                    
                    if !snapshot.rssHistory.isEmpty {
                        MiniSparklineView(samples: Array(snapshot.rssHistory), color: .blue)
                            .frame(height: 30)
                    }
                    
                    Spacer()
                    
                    Text(snapshot.formattedLastUpdated)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                Divider()
                
                // Right side: process list
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(snapshot.topProcesses.prefix(3)) { process in
                        ProcessWidgetRow(process: process)
                    }
                    
                    if snapshot.topProcesses.count > 3 {
                        Text("+\(snapshot.topProcesses.count - 3) more")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        } else {
            emptyView
        }
    }
    
    private var emptyView: some View {
        HStack {
            Spacer()
            VStack {
                Image(systemName: "cpu")
                    .font(.title)
                    .foregroundColor(.secondary)
                Text("No Node processes running")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding()
    }
}

// MARK: - Large Widget

struct LargeWidgetView: View {
    let entry: NodeMemEntry
    
    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 12) {
                // Header
                HStack {
                    Image(systemName: "memorychip")
                        .font(.headline)
                    Text("Node • \(snapshot.processCount) processes")
                        .font(.headline)
                    Spacer()
                    Text(snapshot.formattedTotalRSS)
                        .font(.title2)
                        .fontWeight(.bold)
                }
                
                // Sparkline
                if !snapshot.rssHistory.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Total RSS History")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        SparklineView(
                            samples: Array(snapshot.rssHistory),
                            lineColor: .blue,
                            fillColor: .blue.opacity(0.2),
                            height: 60
                        )
                    }
                }
                
                Divider()
                
                // Process list
                Text("Top Processes")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                ForEach(snapshot.topProcesses.prefix(5)) { process in
                    ProcessWidgetRow(process: process, expanded: true)
                }
                
                Spacer()
                
                // Footer
                HStack {
                    Text("Last updated: \(snapshot.formattedLastUpdated)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                }
            }
            .padding()
        } else {
            emptyView
        }
    }
    
    private var emptyView: some View {
        VStack(spacing: 16) {
            Image(systemName: "cpu")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            
            Text("No Node.js Processes")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text("Start a Node.js application to see memory usage here")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

// MARK: - Process Row for Widget

struct ProcessWidgetRow: View {
    let process: NodeProcess
    var expanded: Bool = false
    
    var body: some View {
        HStack(spacing: 6) {
            // Leak badge
            if let severity = process.leakSeverity {
                Text(severity.rawValue)
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(severity == .critical ? Color.red : Color.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            }
            
            // Label
            Text(process.label)
                .font(.system(size: expanded ? 12 : 10, design: .monospaced))
                .lineLimit(1)
            
            Spacer()
            
            // RSS
            Text(process.formattedRSS)
                .font(.system(size: expanded ? 12 : 10, design: .monospaced))
                .foregroundColor(process.leakSeverity != nil ? .orange : .secondary)
        }
    }
}

// MARK: - Widget Definition

@main
struct NodeMemWidget: Widget {
    let kind: String = "NodeMemWidget"
    
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NodeMemProvider()) { entry in
            NodeMemWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Node Memory")
        .description("Monitor Node.js process memory and detect leaks")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Previews

#if DEBUG
struct NodeMemWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            NodeMemWidgetEntryView(entry: .placeholder)
                .previewContext(WidgetPreviewContext(family: .systemSmall))
                .previewDisplayName("Small")
            
            NodeMemWidgetEntryView(entry: .placeholder)
                .previewContext(WidgetPreviewContext(family: .systemMedium))
                .previewDisplayName("Medium")
            
            NodeMemWidgetEntryView(entry: .placeholder)
                .previewContext(WidgetPreviewContext(family: .systemLarge))
                .previewDisplayName("Large")
            
            NodeMemWidgetEntryView(entry: .empty)
                .previewContext(WidgetPreviewContext(family: .systemMedium))
                .previewDisplayName("Empty")
        }
    }
}
#endif
