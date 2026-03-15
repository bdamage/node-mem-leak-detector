// ProcessScanner.swift
// Native macOS process enumeration for Node.js processes

import Foundation
import Darwin

class ProcessScanner {
    
    /// Scan only Node.js PIDs (lightweight, used for auto-refresh triggers)
    func scanNodePIDs() -> [Int32] {
        var nodePIDs: [Int32] = []

        let pids = listAllPIDs()
        for pid in pids {
            guard let execPath = getProcessPath(pid: pid) else { continue }
            guard isNodeProcess(path: execPath) else { continue }
            nodePIDs.append(pid)
        }

        return nodePIDs
    }
    
    /// Scan for running Node.js processes
    func scanNodeProcesses() -> [NodeProcess] {
        var processes: [NodeProcess] = []
        
        // Get list of all PIDs
        let pids = listAllPIDs()
        
        for pid in pids {
            // Get executable path
            guard let execPath = getProcessPath(pid: pid) else { continue }
            
            // Check if this is a Node.js process
            guard isNodeProcess(path: execPath) else { continue }
            
            // Get RSS memory
            let rssMB = getProcessRSS(pid: pid)
            guard rssMB > 0 else { continue }
            
            // Get command line arguments
            let args = getProcessArgs(pid: pid)
            
            // Extract label
            let label = extractLabel(execPath: execPath, args: args)
            
            // Get listening ports
            let ports = getListeningPorts(pid: pid)
            
            let process = NodeProcess(
                pid: pid,
                label: label,
                rssMB: rssMB,
                listeningPorts: ports.isEmpty ? nil : ports,
                leakSeverity: nil,
                leakDetails: nil
            )
            processes.append(process)
        }
        
        return processes
    }
    
    // MARK: - Port Detection
    
    /// Get listening ports for a PID using lsof
    private func getListeningPorts(pid: Int32) -> [UInt16] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-p", "\(pid)", "-a"]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        
        var ports: [UInt16] = []
        
        do {
            try task.run()
            task.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                // Parse lsof output - looking for lines with port numbers
                // Format: node    12345 user   23u  IPv4  0x...      0t0  TCP *:3000 (LISTEN)
                let lines = output.components(separatedBy: .newlines)
                for line in lines {
                    // Extract port from patterns like *:3000 or 127.0.0.1:3000
                    if let match = line.range(of: ":(\\d+)\\s*\\(LISTEN\\)", options: .regularExpression) {
                        let portRange = line[match]
                        let portString = portRange.replacing("(LISTEN)", with: "")
                            .trimmingCharacters(in: .whitespaces)
                            .split(separator: ":").last.map(String.init) ?? ""
                        if let port = UInt16(portString.trimmingCharacters(in: .whitespaces)) {
                            if !ports.contains(port) {
                                ports.append(port)
                            }
                        }
                    }
                }
            }
        } catch {
            // Ignore errors - process may not have any listening ports
        }
        
        return ports.sorted()
    }
    
    // MARK: - Kill Process
    
    /// Kill a process by PID
    static func killProcess(pid: Int32, force: Bool = false) -> Bool {
        let signal: Int32 = force ? SIGKILL : SIGTERM
        let result = kill(pid, signal)
        return result == 0
    }
    
    // MARK: - Native Process APIs
    
    /// List all PIDs using proc_listpids
    private func listAllPIDs() -> [Int32] {
        // Get buffer size needed
        let bufferSize = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard bufferSize > 0 else { return [] }
        
        // Allocate buffer
        let pidCount = Int(bufferSize) / MemoryLayout<Int32>.size
        var pids = [Int32](repeating: 0, count: pidCount)
        
        // Get PIDs
        let actualSize = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, bufferSize)
        guard actualSize > 0 else { return [] }
        
        let actualCount = Int(actualSize) / MemoryLayout<Int32>.size
        return Array(pids.prefix(actualCount)).filter { $0 > 0 }
    }
    
    /// Get executable path for a PID using proc_pidpath
    private func getProcessPath(pid: Int32) -> String? {
        var pathBuffer = [CChar](repeating: 0, count: Int(PROC_PIDPATHINFO_MAXSIZE))
        let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(PROC_PIDPATHINFO_MAXSIZE))
        
        guard pathLength > 0 else { return nil }
        return String(cString: pathBuffer)
    }
    
    /// Get RSS memory for a PID using proc_pidinfo
    private func getProcessRSS(pid: Int32) -> Double {
        var taskInfo = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        
        let result = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, size)
        guard result == size else {
            // Fallback to ps command
            return getProcessRSSFallback(pid: pid)
        }
        
        // pti_resident_size is in bytes, convert to MB
        return Double(taskInfo.pti_resident_size) / (1024 * 1024)
    }
    
    /// Fallback RSS retrieval using ps command
    private func getProcessRSSFallback(pid: Int32) -> Double {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-o", "rss=", "-p", "\(pid)"]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        
        do {
            try task.run()
            task.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               let rssKB = Double(output) {
                return rssKB / 1024 // Convert KB to MB
            }
        } catch {
            // Ignore errors
        }
        
        return 0
    }
    
    /// Get command line arguments for a PID
    private func getProcessArgs(pid: Int32) -> [String] {
        // Use sysctl to get process arguments
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size: Int = 0
        
        // Get size needed
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else {
            return getProcessArgsFallback(pid: pid)
        }
        
        // Allocate buffer
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else {
            return getProcessArgsFallback(pid: pid)
        }
        
        // Parse the buffer
        // First 4 bytes are argc
        guard size > MemoryLayout<Int32>.size else { return [] }
        
        var args: [String] = []
        var position = MemoryLayout<Int32>.size
        
        // Skip the executable path (first null-terminated string after argc)
        while position < size && buffer[position] != 0 {
            position += 1
        }
        
        // Skip nulls between exec path and arguments
        while position < size && buffer[position] == 0 {
            position += 1
        }
        
        // Parse arguments
        while position < size {
            let argStart = position
            while position < size && buffer[position] != 0 {
                position += 1
            }
            
            if position > argStart {
                let arg = String(cString: Array(buffer[argStart..<position]) + [0])
                if !arg.isEmpty {
                    args.append(arg)
                }
            }
            position += 1
        }
        
        return args
    }
    
    /// Fallback to ps for arguments
    private func getProcessArgsFallback(pid: Int32) -> [String] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-o", "args=", "-p", "\(pid)"]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        
        do {
            try task.run()
            task.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                return output.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            }
        } catch {
            // Ignore errors
        }
        
        return []
    }
    
    // MARK: - Node Process Detection
    
    /// Check if a path is a Node.js executable
    private func isNodeProcess(path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        let basename = url.lastPathComponent
        
        // Direct match for "node"
        if basename == "node" {
            return true
        }
        
        // Match versioned node binaries (node20, node18, etc.)
        if basename.hasPrefix("node") {
            let suffix = String(basename.dropFirst(4))
            // Check if suffix is numeric or empty
            if suffix.isEmpty || suffix.allSatisfy({ $0.isNumber }) {
                return true
            }
        }
        
        // Check if path ends with /node
        if path.hasSuffix("/node") {
            return true
        }
        
        return false
    }
    
    // MARK: - Label Extraction
    
    /// Extract a human-readable label from process args
    private func extractLabel(execPath: String, args: [String]) -> String {
        // Look for common patterns first
        let argsString = args.joined(separator: " ").lowercased()
        
        // Detect common Node.js frameworks/tools
        let patterns: [(pattern: String, label: String)] = [
            ("next dev", "next dev"),
            ("next start", "next start"),
            ("next build", "next build"),
            ("vite", "vite"),
            ("nest start", "nest"),
            ("ts-node", "ts-node"),
            ("tsx", "tsx"),
            ("nodemon", "nodemon"),
            ("pm2", "pm2"),
            ("electron", "electron"),
            ("webpack", "webpack"),
            ("esbuild", "esbuild"),
            ("nuxt", "nuxt"),
        ]
        
        for (pattern, label) in patterns {
            if argsString.contains(pattern) {
                return sanitizeLabel(label)
            }
        }
        
        // Look for .js or .ts file in arguments
        for arg in args {
            let lower = arg.lowercased()
            if lower.hasSuffix(".js") || lower.hasSuffix(".ts") || lower.hasSuffix(".mjs") || lower.hasSuffix(".cjs") {
                // Extract just the filename
                let url = URL(fileURLWithPath: arg)
                return sanitizeLabel(url.lastPathComponent)
            }
        }
        
        // Look for npm script indicators
        if argsString.contains("npm") {
            if let scriptIdx = args.firstIndex(of: "run"),
               scriptIdx + 1 < args.count {
                return sanitizeLabel("npm:\(args[scriptIdx + 1])")
            }
            return sanitizeLabel("npm")
        }
        
        // Default: use "node" or extract from path
        let basename = URL(fileURLWithPath: execPath).lastPathComponent
        return sanitizeLabel(basename)
    }

    private func sanitizeLabel(_ label: String) -> String {
        var sanitized = label

        sanitized = sanitized.replacingOccurrences(
            of: "(?i)(token|apikey|api_key|secret|password|passwd|pwd|bearer|auth)=\\S+",
            with: "$1=<redacted>",
            options: .regularExpression
        )

        sanitized = sanitized.replacingOccurrences(
            of: "(?i)(token|apikey|api_key|secret|password|passwd|pwd|bearer|auth):\\S+",
            with: "$1:<redacted>",
            options: .regularExpression
        )

        let directSecretPatterns = [
            "(?i)ghp_[A-Za-z0-9]{20,}",
            "(?i)sk-[A-Za-z0-9]{20,}",
            "(?i)xox[baprs]-[A-Za-z0-9-]{10,}"
        ]

        for pattern in directSecretPatterns {
            sanitized = sanitized.replacingOccurrences(
                of: pattern,
                with: "<redacted>",
                options: .regularExpression
            )
        }

        if sanitized.count > 48 {
            sanitized = String(sanitized.prefix(45)) + "..."
        }

        return sanitized
    }
}

// MARK: - Darwin API Declarations

// These are declared in libproc.h but not exposed to Swift
@_silgen_name("proc_listpids")
func proc_listpids(_ type: UInt32, _ typeinfo: UInt32, _ buffer: UnsafeMutableRawPointer?, _ buffersize: Int32) -> Int32

@_silgen_name("proc_pidpath")
func proc_pidpath(_ pid: Int32, _ buffer: UnsafeMutableRawPointer, _ buffersize: UInt32) -> Int32

@_silgen_name("proc_pidinfo")
func proc_pidinfo(_ pid: Int32, _ flavor: Int32, _ arg: UInt64, _ buffer: UnsafeMutableRawPointer, _ buffersize: Int32) -> Int32

let PROC_ALL_PIDS: Int32 = 1
let PROC_PIDPATHINFO_MAXSIZE: Int32 = 4096
let PROC_PIDTASKINFO: Int32 = 4

struct proc_taskinfo {
    var pti_virtual_size: UInt64 = 0
    var pti_resident_size: UInt64 = 0
    var pti_total_user: UInt64 = 0
    var pti_total_system: UInt64 = 0
    var pti_threads_user: UInt64 = 0
    var pti_threads_system: UInt64 = 0
    var pti_policy: Int32 = 0
    var pti_faults: Int32 = 0
    var pti_pageins: Int32 = 0
    var pti_cow_faults: Int32 = 0
    var pti_messages_sent: Int32 = 0
    var pti_messages_received: Int32 = 0
    var pti_syscalls_mach: Int32 = 0
    var pti_syscalls_unix: Int32 = 0
    var pti_csw: Int32 = 0
    var pti_threadnum: Int32 = 0
    var pti_numrunning: Int32 = 0
    var pti_priority: Int32 = 0
}
