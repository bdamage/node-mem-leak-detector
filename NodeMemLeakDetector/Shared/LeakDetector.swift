// LeakDetector.swift
// Per-process memory leak detection using heuristics

import Foundation

class LeakDetector {
    
    // MARK: - Configuration
    
    /// Minimum window length in hours for leak evaluation
    private let minimumWindowHours: Double = 2.0
    
    /// Minimum number of samples required
    private let minimumSamples = 8
    
    // MARK: - Evaluation
    
    /// Evaluate a PID's history for leak suspicion
    /// Returns severity (if any) and diagnostic details
    func evaluate(history: PIDHistory) -> (LeakSeverity?, LeakDetails?) {
        let samples = history.samples
        
        // Need sufficient data
        guard samples.count >= minimumSamples else {
            return (nil, nil)
        }
        
        // Get time window
        guard let firstSample = samples.first,
              let lastSample = samples.last else {
            return (nil, nil)
        }
        
        let windowHours = lastSample.timestamp.timeIntervalSince(firstSample.timestamp) / 3600
        
        // Need minimum window
        guard windowHours >= minimumWindowHours else {
            return (nil, nil)
        }
        
        // Calculate metrics
        let metrics = calculateMetrics(samples: samples, windowHours: windowHours)
        let thresholds = Settings.shared.sensitivity.thresholds
        
        // Create details for diagnostics
        let details = LeakDetails(
            netGrowthMB: metrics.netGrowthMB,
            growthPercent: metrics.growthPercent,
            slopeMBPerMin: metrics.slopeMBPerMin,
            dropRatio: metrics.dropRatio,
            windowHours: windowHours,
            consecutiveEvaluations: history.consecutiveLeakEvaluations
        )
        
        // Check warning thresholds (ALL must be true)
        let meetsGrowthThreshold = metrics.netGrowthMB >= thresholds.netGrowthMB || 
                                   metrics.growthPercent >= thresholds.growthPercent
        let meetsSlopeThreshold = metrics.slopeMBPerMin >= thresholds.slopeMBPerMin
        let meetsDropThreshold = metrics.dropRatio <= thresholds.dropRatio
        
        let isWarning = meetsGrowthThreshold && meetsSlopeThreshold && meetsDropThreshold
        
        if !isWarning {
            return (nil, details)
        }
        
        // Check critical thresholds
        let isCritical = metrics.netGrowthMB >= thresholds.criticalNetGrowthMB &&
                        metrics.slopeMBPerMin >= thresholds.criticalSlopeMBPerMin &&
                        history.consecutiveLeakEvaluations >= thresholds.consecutiveRequired
        
        if isCritical {
            return (.critical, details)
        } else {
            return (.warning, details)
        }
    }
    
    // MARK: - Metrics Calculation
    
    private struct LeakMetrics {
        let netGrowthMB: Double
        let growthPercent: Double
        let slopeMBPerMin: Double
        let dropRatio: Double
    }
    
    private func calculateMetrics(samples: [Sample], windowHours: Double) -> LeakMetrics {
        guard samples.count >= 2 else {
            return LeakMetrics(netGrowthMB: 0, growthPercent: 0, slopeMBPerMin: 0, dropRatio: 1.0)
        }
        
        let rssStart = samples.first!.rssMB
        let rssEnd = samples.last!.rssMB
        
        // Net growth
        let netGrowthMB = rssEnd - rssStart
        
        // Growth percent
        let growthPercent = netGrowthMB / max(rssStart, 1.0)
        
        // Slope using robust median-of-deltas approach
        let slopeMBPerMin = calculateRobustSlope(samples: samples)
        
        // Drop ratio
        let dropRatio = calculateDropRatio(samples: samples)
        
        return LeakMetrics(
            netGrowthMB: netGrowthMB,
            growthPercent: growthPercent,
            slopeMBPerMin: slopeMBPerMin,
            dropRatio: dropRatio
        )
    }
    
    /// Calculate slope using median of deltas (more robust than linear regression)
    private func calculateRobustSlope(samples: [Sample]) -> Double {
        guard samples.count >= 2 else { return 0 }
        
        var slopes: [Double] = []
        
        for i in 1..<samples.count {
            let deltaRSS = samples[i].rssMB - samples[i-1].rssMB
            let deltaTime = samples[i].timestamp.timeIntervalSince(samples[i-1].timestamp) / 60 // minutes
            
            if deltaTime > 0 {
                slopes.append(deltaRSS / deltaTime)
            }
        }
        
        guard !slopes.isEmpty else { return 0 }
        
        // Return median slope
        let sorted = slopes.sorted()
        let mid = sorted.count / 2
        
        if sorted.count % 2 == 0 {
            return (sorted[mid - 1] + sorted[mid]) / 2
        } else {
            return sorted[mid]
        }
    }
    
    /// Calculate drop ratio (proportion of intervals where RSS decreased)
    private func calculateDropRatio(samples: [Sample]) -> Double {
        guard samples.count >= 2 else { return 1.0 }
        
        var dropCount = 0
        var totalIntervals = 0
        
        for i in 1..<samples.count {
            totalIntervals += 1
            if samples[i].rssMB < samples[i-1].rssMB {
                dropCount += 1
            }
        }
        
        return Double(dropCount) / Double(totalIntervals)
    }
    
    // MARK: - Linear Regression (alternative slope calculation)
    
    /// Calculate slope using linear regression (for reference/comparison)
    func calculateLinearRegressionSlope(samples: [Sample]) -> Double {
        guard samples.count >= 2 else { return 0 }
        
        let n = Double(samples.count)
        let baseTime = samples.first!.timestamp.timeIntervalSince1970
        
        var sumX: Double = 0
        var sumY: Double = 0
        var sumXY: Double = 0
        var sumX2: Double = 0
        
        for sample in samples {
            let x = (sample.timestamp.timeIntervalSince1970 - baseTime) / 60 // minutes
            let y = sample.rssMB
            
            sumX += x
            sumY += y
            sumXY += x * y
            sumX2 += x * x
        }
        
        let denominator = n * sumX2 - sumX * sumX
        guard denominator != 0 else { return 0 }
        
        let slope = (n * sumXY - sumX * sumY) / denominator
        return slope // MB per minute
    }
    
    // MARK: - Transition Detection
    
    /// Update consecutive evaluation count based on leak detection
    func updateConsecutiveCount(history: inout PIDHistory, isLeakSuspected: Bool) {
        if isLeakSuspected {
            history.consecutiveLeakEvaluations += 1
        } else {
            history.consecutiveLeakEvaluations = 0
        }
    }
    
    /// Determine if a notification state transition occurred
    func detectTransition(previousSeverity: LeakSeverity?, newSeverity: LeakSeverity?) -> TransitionType? {
        switch (previousSeverity, newSeverity) {
        case (nil, .warning):
            return .newWarning
        case (nil, .critical):
            return .newCritical
        case (.warning, .critical):
            return .escalatedToCritical
        case (.warning, nil), (.critical, nil):
            return .resolved
        case (.critical, .warning):
            return .deescalatedToWarning
        default:
            return nil
        }
    }
}

enum TransitionType {
    case newWarning
    case newCritical
    case escalatedToCritical
    case resolved
    case deescalatedToWarning
    
    var shouldNotify: Bool {
        switch self {
        case .newWarning, .newCritical, .escalatedToCritical:
            return true
        case .resolved, .deescalatedToWarning:
            return false
        }
    }
}
