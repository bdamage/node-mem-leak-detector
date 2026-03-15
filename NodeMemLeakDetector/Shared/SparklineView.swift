// SparklineView.swift
// Compact sparkline chart for memory history visualization

import SwiftUI

struct SparklineView: View {
    let samples: [Sample]
    var lineColor: Color = .blue
    var fillColor: Color = .blue.opacity(0.2)
    var height: CGFloat = 30
    var showMinMax: Bool = false
    @State private var horizontalOffset: CGFloat = 0
    
    var body: some View {
        GeometryReader { geometry in
            if samples.count >= 2 {
                sparklineContent(in: geometry.size)
                    .offset(x: horizontalOffset)
                    .clipped()
                    .onAppear {
                        horizontalOffset = 0
                    }
                    .onChange(of: animationSignature) { _, _ in
                        let stepX = geometry.size.width / CGFloat(max(samples.count - 1, 1))
                        horizontalOffset = stepX
                        withAnimation(.linear(duration: 0.22)) {
                            horizontalOffset = 0
                        }
                    }
            } else {
                noDataView
            }
        }
        .frame(height: height)
    }

    private var animationSignature: String {
        let last = samples.last
        return "\(samples.count)-\(last?.timestamp.timeIntervalSince1970 ?? 0)-\(last?.rssMB ?? 0)"
    }
    
    @ViewBuilder
    private func sparklineContent(in size: CGSize) -> some View {
        let values = samples.map { $0.rssMB }
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 1
        let range = max(maxVal - minVal, 1) // Avoid division by zero
        
        ZStack(alignment: .topLeading) {
            // Fill area
            Path { path in
                let stepX = size.width / CGFloat(samples.count - 1)
                
                path.move(to: CGPoint(x: 0, y: size.height))
                
                for (index, sample) in samples.enumerated() {
                    let x = CGFloat(index) * stepX
                    let normalizedY = (sample.rssMB - minVal) / range
                    let y = size.height - (normalizedY * size.height)
                    
                    if index == 0 {
                        path.addLine(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
            }
            .fill(fillColor)
            
            // Line
            Path { path in
                let stepX = size.width / CGFloat(samples.count - 1)
                
                for (index, sample) in samples.enumerated() {
                    let x = CGFloat(index) * stepX
                    let normalizedY = (sample.rssMB - minVal) / range
                    let y = size.height - (normalizedY * size.height)
                    
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(lineColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            
            // Current value dot
            if let lastSample = samples.last {
                let x = size.width
                let normalizedY = (lastSample.rssMB - minVal) / range
                let y = size.height - (normalizedY * size.height)
                
                Circle()
                    .fill(lineColor)
                    .frame(width: 4, height: 4)
                    .position(x: x, y: y)
            }
            
            // Min/Max labels
            if showMinMax {
                VStack {
                    Text(formatMB(maxVal))
                        .font(.system(size: 8))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(formatMB(minVal))
                        .font(.system(size: 8))
                        .foregroundColor(.secondary)
                }
            }
        }
    }
    
    private var noDataView: some View {
        HStack {
            Spacer()
            Text("No data")
                .font(.caption2)
                .foregroundColor(.secondary)
            Spacer()
        }
    }
    
    private func formatMB(_ mb: Double) -> String {
        if mb >= 1024 {
            return String(format: "%.1fG", mb / 1024)
        } else {
            return String(format: "%.0fM", mb)
        }
    }
}

// MARK: - Mini Sparkline (for widget)

struct MiniSparklineView: View {
    let samples: [Sample]
    var color: Color = .blue
    
    var body: some View {
        GeometryReader { geometry in
            if samples.count >= 2 {
                miniSparkline(in: geometry.size)
            }
        }
    }
    
    private func miniSparkline(in size: CGSize) -> some View {
        let values = samples.map { $0.rssMB }
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 1
        let range = max(maxVal - minVal, 1)
        
        return Path { path in
            let stepX = size.width / CGFloat(max(samples.count - 1, 1))
            
            for (index, sample) in samples.enumerated() {
                let x = CGFloat(index) * stepX
                let normalizedY = (sample.rssMB - minVal) / range
                let y = size.height - (normalizedY * size.height * 0.8) - (size.height * 0.1)
                
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
        }
        .stroke(color, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - Trend Indicator

enum MemoryTrend {
    case increasing
    case stable
    case decreasing
    
    var icon: String {
        switch self {
        case .increasing: return "arrow.up.right"
        case .stable: return "arrow.right"
        case .decreasing: return "arrow.down.right"
        }
    }
    
    var color: Color {
        switch self {
        case .increasing: return .orange
        case .stable: return .secondary
        case .decreasing: return .green
        }
    }
}

struct TrendIndicator: View {
    let samples: [Sample]
    
    var trend: MemoryTrend {
        guard samples.count >= 2 else { return .stable }
        
        let recent = Array(samples.suffix(5))
        guard recent.count >= 2 else { return .stable }
        
        let start = recent.first!.rssMB
        let end = recent.last!.rssMB
        let change = (end - start) / max(start, 1)
        
        if change > 0.05 {
            return .increasing
        } else if change < -0.05 {
            return .decreasing
        } else {
            return .stable
        }
    }
    
    var body: some View {
        Image(systemName: trend.icon)
            .foregroundColor(trend.color)
            .font(.caption)
    }
}

// MARK: - Preview

#if DEBUG
struct SparklineView_Previews: PreviewProvider {
    static var sampleData: [Sample] {
        let now = Date()
        return (0..<20).map { i in
            Sample(
                timestamp: now.addingTimeInterval(Double(i) * 300),
                rssMB: Double(100 + i * 5 + Int.random(in: -10...10))
            )
        }
    }
    
    static var previews: some View {
        VStack(spacing: 20) {
            SparklineView(samples: sampleData)
                .frame(width: 200, height: 40)
            
            SparklineView(samples: sampleData, lineColor: .orange, fillColor: .orange.opacity(0.2), showMinMax: true)
                .frame(width: 200, height: 60)
            
            MiniSparklineView(samples: sampleData, color: .green)
                .frame(width: 60, height: 20)
        }
        .padding()
    }
}
#endif
