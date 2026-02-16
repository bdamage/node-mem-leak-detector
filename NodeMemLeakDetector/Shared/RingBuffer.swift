// RingBuffer.swift
// Ring buffer implementation with downsampling and cleanup for bounded storage

import Foundation

enum RingBuffer {
    
    // MARK: - Configuration
    
    /// Maximum points per time series (24h @ 5 min = 288)
    static let maxPointsPerSeries = 288
    
    /// Target window in hours
    static let targetWindowHours = 24
    
    /// Grace period for keeping stale PID data (hours)
    static let gracePeriodHours = 2
    
    // MARK: - Downsampling
    
    /// Downsample samples to fit within max points, keeping recent data
    /// Uses LTTB-style algorithm to preserve visual characteristics
    static func downsample(_ samples: [Sample], maxPoints: Int, windowHours: Int) -> [Sample] {
        // First, trim to window
        let windowStart = Date().addingTimeInterval(-Double(windowHours) * 60 * 60)
        let trimmed = samples.filter { $0.timestamp >= windowStart }
        
        // If under max, no downsampling needed
        guard trimmed.count > maxPoints else {
            return trimmed
        }
        
        // LTTB (Largest Triangle Three Buckets) downsampling
        return lttbDownsample(trimmed, targetCount: maxPoints)
    }
    
    /// LTTB downsampling algorithm - preserves visual characteristics of the data
    private static func lttbDownsample(_ data: [Sample], targetCount: Int) -> [Sample] {
        guard data.count > targetCount, targetCount >= 2 else {
            return data
        }
        
        var sampled: [Sample] = []
        
        // Always include first point
        sampled.append(data[0])
        
        // Calculate bucket size
        let bucketSize = Double(data.count - 2) / Double(targetCount - 2)
        
        var a = 0 // Index of selected point in previous bucket
        
        for i in 0..<(targetCount - 2) {
            // Calculate bucket boundaries
            let bucketStart = Int(floor(Double(i) * bucketSize)) + 1
            let bucketEnd = Int(floor(Double(i + 1) * bucketSize)) + 1
            
            // Calculate average point for next bucket (for triangle calculation)
            let nextBucketStart = Int(floor(Double(i + 1) * bucketSize)) + 1
            let nextBucketEnd = min(Int(floor(Double(i + 2) * bucketSize)) + 1, data.count)
            
            var avgX: Double = 0
            var avgY: Double = 0
            let avgRangeStart = min(nextBucketStart, data.count - 1)
            let avgRangeEnd = min(nextBucketEnd, data.count)
            let avgRangeLength = avgRangeEnd - avgRangeStart
            
            if avgRangeLength > 0 {
                for j in avgRangeStart..<avgRangeEnd {
                    avgX += data[j].timestamp.timeIntervalSince1970
                    avgY += data[j].rssMB
                }
                avgX /= Double(avgRangeLength)
                avgY /= Double(avgRangeLength)
            }
            
            // Find the point in the current bucket that creates the largest triangle
            let pointAX = data[a].timestamp.timeIntervalSince1970
            let pointAY = data[a].rssMB
            
            var maxArea: Double = -1
            var maxAreaIndex = bucketStart
            
            for j in bucketStart..<min(bucketEnd, data.count) {
                // Calculate triangle area using cross product
                let area = abs(
                    (pointAX - avgX) * (data[j].rssMB - pointAY) -
                    (pointAX - data[j].timestamp.timeIntervalSince1970) * (avgY - pointAY)
                ) / 2
                
                if area > maxArea {
                    maxArea = area
                    maxAreaIndex = j
                }
            }
            
            sampled.append(data[maxAreaIndex])
            a = maxAreaIndex
        }
        
        // Always include last point
        sampled.append(data[data.count - 1])
        
        return sampled
    }
    
    // MARK: - Cleanup
    
    /// Clean up stale PID data
    /// - Removes PIDs that haven't been seen for longer than grace period
    /// - Handles PID reuse by checking label changes
    static func cleanupStalePIDs(
        _ histories: [Int32: PIDHistory],
        activePIDs: Set<Int32>,
        graceHours: Int
    ) -> [Int32: PIDHistory] {
        let cutoffTime = Date().addingTimeInterval(-Double(graceHours) * 60 * 60)
        
        var cleaned: [Int32: PIDHistory] = [:]
        
        for (pid, var history) in histories {
            if activePIDs.contains(pid) {
                // PID is active, update lastSeen
                history.lastSeen = Date()
                cleaned[pid] = history
            } else {
                // PID is inactive, check grace period
                if let lastSeen = history.lastSeen, lastSeen >= cutoffTime {
                    // Within grace period, keep it
                    cleaned[pid] = history
                }
                // Otherwise, discard
            }
        }
        
        return cleaned
    }
    
    /// Check if a PID appears to be reused (different process)
    /// This helps avoid false leak detection when a new process takes an old PID
    static func isPIDReused(oldLabel: String, newLabel: String) -> Bool {
        // If labels are completely different, likely reused
        if oldLabel != newLabel {
            // Check for similarity
            let oldWords = Set(oldLabel.lowercased().components(separatedBy: .whitespaces))
            let newWords = Set(newLabel.lowercased().components(separatedBy: .whitespaces))
            
            let intersection = oldWords.intersection(newWords)
            let union = oldWords.union(newWords)
            
            // Jaccard similarity
            let similarity = Double(intersection.count) / Double(max(union.count, 1))
            
            // If less than 30% similar, consider it reused
            return similarity < 0.3
        }
        
        return false
    }
    
    /// Reset history for a PID (used when PID reuse is detected)
    static func resetHistory(for pid: Int32, in histories: inout [Int32: PIDHistory], newLabel: String, initialSample: Sample) {
        histories[pid] = PIDHistory(
            pid: pid,
            label: newLabel,
            samples: [initialSample],
            lastSeen: Date(),
            consecutiveLeakEvaluations: 0
        )
    }
    
    // MARK: - Statistics
    
    /// Calculate storage statistics
    static func calculateStorageStats(for histories: [Int32: PIDHistory]) -> StorageStats {
        let totalPoints = histories.values.reduce(0) { $0 + $1.samples.count }
        let oldestSample = histories.values
            .flatMap { $0.samples }
            .map { $0.timestamp }
            .min()
        let newestSample = histories.values
            .flatMap { $0.samples }
            .map { $0.timestamp }
            .max()
        
        return StorageStats(
            processCount: histories.count,
            totalDataPoints: totalPoints,
            oldestDataPoint: oldestSample,
            newestDataPoint: newestSample
        )
    }
}

struct StorageStats {
    let processCount: Int
    let totalDataPoints: Int
    let oldestDataPoint: Date?
    let newestDataPoint: Date?
    
    var timeSpan: TimeInterval? {
        guard let oldest = oldestDataPoint, let newest = newestDataPoint else { return nil }
        return newest.timeIntervalSince(oldest)
    }
    
    var formattedTimeSpan: String {
        guard let span = timeSpan else { return "No data" }
        
        let hours = span / 3600
        if hours >= 24 {
            return String(format: "%.1f days", hours / 24)
        } else if hours >= 1 {
            return String(format: "%.1f hours", hours)
        } else {
            return String(format: "%.0f minutes", span / 60)
        }
    }
}
